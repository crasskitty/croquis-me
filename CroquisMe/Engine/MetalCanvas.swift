import CoreGraphics
import Foundation
import Metal
import simd

/// Undo for pixels: what a rectangle of one layer looked like before and after a change.
struct PixelPatch {
    var layerID: UUID
    var region: MTLRegion
    var before: Data
    var after: Data
}

/// The GPU side of the drawing engine: layer textures, stamping, compositing and presenting.
/// Everything is premultiplied RGBA8 at the document size. Runs on the main thread.
final class MetalCanvas {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let width: Int
    let height: Int

    private let stampPipeline: MTLRenderPipelineState
    private let commitNormal: MTLRenderPipelineState
    private let commitErase: MTLRenderPipelineState
    private let commitAlphaLock: MTLRenderPipelineState
    private let compositePipeline: MTLRenderPipelineState
    private let presentPipeline: MTLRenderPipelineState

    private(set) var layers: [UUID: MTLTexture] = [:]
    private var reference: MTLTexture?
    private let strokeTexture: MTLTexture
    private let workTexture: MTLTexture
    private let compositeA: MTLTexture
    private let compositeB: MTLTexture
    private let scratch: MTLTexture
    private(set) var displayTexture: MTLTexture
    private var tipCache: [String: MTLTexture] = [:]
    private let whiteGrain: MTLTexture

    struct ActiveStroke {
        var layerID: UUID
        var brush: Brush
        var color: SIMD4<Float> // straight (not premultiplied) RGB + alpha
        var isEraser: Bool
        var grainOffset: SIMD2<Float>
    }

    private(set) var activeStroke: ActiveStroke?
    var predictedStamps: [Stamp] = []

    /// `library` is for tests that compile Shaders.metal from source; the app uses the default library.
    init?(width: Int, height: Int, drawablePixelFormat: MTLPixelFormat, device: MTLDevice? = MTLCreateSystemDefaultDevice(), library: MTLLibrary? = nil) {
        guard let device, let queue = device.makeCommandQueue(), let library = library ?? device.makeDefaultLibrary() else { return nil }
        self.device = device
        self.queue = queue
        self.width = width
        self.height = height

        func pipeline(_ vertex: String, _ fragment: String, format: MTLPixelFormat, blend: ((MTLRenderPipelineColorAttachmentDescriptor) -> Void)?) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.colorAttachments[0].pixelFormat = format
            if let blend {
                descriptor.colorAttachments[0].isBlendingEnabled = true
                blend(descriptor.colorAttachments[0])
            }
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        let over: (MTLRenderPipelineColorAttachmentDescriptor) -> Void = { a in
            a.sourceRGBBlendFactor = .one; a.destinationRGBBlendFactor = .oneMinusSourceAlpha
            a.sourceAlphaBlendFactor = .one; a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        let erase: (MTLRenderPipelineColorAttachmentDescriptor) -> Void = { a in
            a.sourceRGBBlendFactor = .zero; a.destinationRGBBlendFactor = .oneMinusSourceAlpha
            a.sourceAlphaBlendFactor = .zero; a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        let alphaLock: (MTLRenderPipelineColorAttachmentDescriptor) -> Void = { a in
            a.sourceRGBBlendFactor = .destinationAlpha; a.destinationRGBBlendFactor = .oneMinusSourceAlpha
            a.sourceAlphaBlendFactor = .zero; a.destinationAlphaBlendFactor = .one
        }
        guard let stamp = pipeline("stampVertex", "stampFragment", format: .rgba8Unorm, blend: over),
              let commitNormal = pipeline("fullscreenVertex", "commitFragment", format: .rgba8Unorm, blend: over),
              let commitErase = pipeline("fullscreenVertex", "commitFragment", format: .rgba8Unorm, blend: erase),
              let commitAlphaLock = pipeline("fullscreenVertex", "commitFragment", format: .rgba8Unorm, blend: alphaLock),
              let composite = pipeline("fullscreenVertex", "compositeFragment", format: .rgba8Unorm, blend: nil),
              let present = pipeline("presentVertex", "presentFragment", format: drawablePixelFormat, blend: nil) else { return nil }
        stampPipeline = stamp
        self.commitNormal = commitNormal
        self.commitErase = commitErase
        self.commitAlphaLock = commitAlphaLock
        compositePipeline = composite
        presentPipeline = present

        func texture(_ format: MTLPixelFormat = .rgba8Unorm, _ w: Int, _ h: Int) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
            descriptor.usage = [.shaderRead, .renderTarget]
            descriptor.storageMode = .shared
            return device.makeTexture(descriptor: descriptor)
        }
        guard let stroke = texture(.rgba8Unorm, width, height), let work = texture(.rgba8Unorm, width, height),
              let a = texture(.rgba8Unorm, width, height), let b = texture(.rgba8Unorm, width, height),
              let scratch = texture(.rgba8Unorm, width, height), let white = texture(.r8Unorm, 1, 1) else { return nil }
        strokeTexture = stroke; workTexture = work; compositeA = a; compositeB = b; self.scratch = scratch
        displayTexture = a
        var one: UInt8 = 255
        white.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &one, bytesPerRow: 1)
        whiteGrain = white
    }

    private func makeLayerTexture() -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead, .renderTarget]
        descriptor.storageMode = .shared
        return device.makeTexture(descriptor: descriptor)
    }

    // MARK: - Layers

    func ensureLayer(_ id: UUID) {
        guard layers[id] == nil, let texture = makeLayerTexture() else { return }
        clear(texture)
        layers[id] = texture
    }

    func removeLayer(_ id: UUID) { layers[id] = nil }

    func removeAllLayers() { layers.removeAll() }

    func duplicateLayer(_ source: UUID, as copy: UUID) {
        guard let from = layers[source], let to = makeLayerTexture() else { return }
        blit(from, to)
        layers[copy] = to
    }

    func clear(_ texture: MTLTexture, color: MTLClearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)) {
        guard let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = color
        pass.colorAttachments[0].storeAction = .store
        buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
    }

    /// Clears a layer and returns the undo patch.
    func clearLayer(_ id: UUID) -> PixelPatch? {
        guard let texture = layers[id] else { return nil }
        let region = MTLRegionMake2D(0, 0, width, height)
        let before = read(texture, region)
        clear(texture)
        return PixelPatch(layerID: id, region: region, before: before, after: read(texture, region))
    }

    /// Draws `upper` into `lower` with its blend mode and opacity; returns the patch for `lower`.
    func mergeDown(upper: LayerInfo, into lower: UUID) -> PixelPatch? {
        guard let top = layers[upper.id], let bottom = layers[lower], let buffer = queue.makeCommandBuffer() else { return nil }
        let region = MTLRegionMake2D(0, 0, width, height)
        let before = read(bottom, region)
        encodeComposite(buffer, base: bottom, layer: top, opacity: Float(upper.opacity), mode: upper.blendMode, into: scratch)
        encodeBlit(buffer, scratch, bottom)
        buffer.commit()
        buffer.waitUntilCompleted()
        return PixelPatch(layerID: lower, region: region, before: before, after: read(bottom, region))
    }

    func apply(_ patch: PixelPatch, useBefore: Bool) {
        guard let texture = layers[patch.layerID] else { return }
        let bytes = useBefore ? patch.before : patch.after
        bytes.withUnsafeBytes { raw in
            texture.replace(region: patch.region, mipmapLevel: 0, withBytes: raw.baseAddress!, bytesPerRow: patch.region.size.width * 4)
        }
    }

    /// The whole layer, tightly packed, after the GPU has finished. Used by fill and smudge.
    func readLayer(_ id: UUID) -> [UInt8]? {
        guard let texture = layers[id] else { return nil }
        finish()
        return [UInt8](read(texture, MTLRegionMake2D(0, 0, width, height)))
    }

    /// Writes a sub-rectangle of a full-frame buffer. `pixels` is `width * height * 4` bytes, row stride `width * 4`.
    func writeLayer(_ id: UUID, pixels: [UInt8], region: MTLRegion) {
        guard let texture = layers[id], region.size.width > 0, region.size.height > 0, pixels.count >= width * height * 4 else { return }
        finish()
        pixels.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            let offset = (region.origin.y * width + region.origin.x) * 4
            texture.replace(region: region, mipmapLevel: 0, withBytes: base.advanced(by: offset), bytesPerRow: width * 4)
        }
    }

    func pixelRegion(_ rect: CGRect) -> MTLRegion { clampedRegion(rect) }

    /// Undo patch for a CPU edit. `before` and `after` are full-frame buffers.
    func patch(layer id: UUID, before: [UInt8], after: [UInt8], region: MTLRegion) -> PixelPatch? {
        guard region.size.width > 0, region.size.height > 0 else { return nil }
        guard before.count >= width * height * 4, after.count >= width * height * 4 else { return nil }
        return PixelPatch(layerID: id, region: region, before: pack(before, region), after: pack(after, region))
    }

    private func pack(_ pixels: [UInt8], _ region: MTLRegion) -> Data {
        let rowBytes = region.size.width * 4
        var data = Data(count: rowBytes * region.size.height)
        data.withUnsafeMutableBytes { raw in
            guard let destination = raw.baseAddress else { return }
            for row in 0..<region.size.height {
                let source = ((region.origin.y + row) * width + region.origin.x) * 4
                pixels.withUnsafeBytes { src in
                    if let base = src.baseAddress {
                        destination.advanced(by: row * rowBytes).copyMemory(from: base.advanced(by: source), byteCount: rowBytes)
                    }
                }
            }
        }
        return data
    }

    // MARK: - Reference croquis

    func setReference(_ image: CGImage?) {
        guard let image else { reference = nil; return }
        if reference == nil { reference = makeLayerTexture() }
        if let reference, let bytes = Self.rgbaBytes(image, width: width, height: height) {
            bytes.withUnsafeBytes { raw in
                reference.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: raw.baseAddress!, bytesPerRow: width * 4)
            }
        }
    }

    // MARK: - Strokes

    func beginStroke(_ stroke: ActiveStroke) {
        activeStroke = stroke
        predictedStamps = []
        clear(strokeTexture)
    }

    func cancelStroke() {
        activeStroke = nil
        predictedStamps = []
    }

    /// Draws stamps into the stroke texture. `redraw` clears it first (after an end taper changes earlier stamps).
    func drawStrokeStamps(_ stamps: [Stamp], redraw: Bool) {
        guard let stroke = activeStroke, let buffer = queue.makeCommandBuffer() else { return }
        if redraw { clear(strokeTexture) }
        encodeStamps(buffer, stamps, brush: stroke.brush, color: stroke.color, grainOffset: stroke.grainOffset, into: strokeTexture)
        buffer.commit()
    }

    /// Commits the stroke onto its layer and returns the undo patch covering `bounds`.
    func commitStroke(bounds: CGRect, opacity: Float, alphaLocked: Bool) -> PixelPatch? {
        defer { activeStroke = nil; predictedStamps = [] }
        guard let stroke = activeStroke, let layer = layers[stroke.layerID], let buffer = queue.makeCommandBuffer() else { return nil }
        let region = clampedRegion(bounds)
        guard region.size.width > 0, region.size.height > 0 else { return nil }
        let before = read(layer, region)
        encodeCommit(buffer, into: layer, opacity: opacity, eraser: stroke.isEraser, alphaLocked: alphaLocked)
        buffer.commit()
        buffer.waitUntilCompleted()
        return PixelPatch(layerID: stroke.layerID, region: region, before: before, after: read(layer, region))
    }

    // MARK: - Compositing

    /// Builds the visible picture: paper, reference croquis, then each visible layer (the active stroke shown live).
    @discardableResult
    func composite(stack: LayerStack, strokeOpacity: Float, paper: Bool = true, includeReference: Bool = true, includeStroke: Bool = true) -> MTLTexture {
        guard let buffer = queue.makeCommandBuffer() else { return displayTexture }
        var base = compositeA, target = compositeB
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = base
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = paper ? MTLClearColor(red: 1, green: 1, blue: 1, alpha: 1) : MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()

        if includeReference, stack.showReference, let reference {
            encodeComposite(buffer, base: base, layer: reference, opacity: Float(stack.referenceOpacity), mode: .normal, into: target)
            swap(&base, &target)
        }
        for info in stack.layers where info.isVisible {
            guard var texture = layers[info.id] else { continue }
            if includeStroke, let stroke = activeStroke, stroke.layerID == info.id {
                encodeBlit(buffer, texture, workTexture)
                encodeCommit(buffer, into: workTexture, opacity: strokeOpacity, eraser: stroke.isEraser, alphaLocked: info.alphaLocked)
                if !predictedStamps.isEmpty && !stroke.isEraser {
                    var color = stroke.color
                    color.w *= strokeOpacity
                    encodeStamps(buffer, predictedStamps, brush: stroke.brush, color: color, grainOffset: stroke.grainOffset, into: workTexture)
                }
                texture = workTexture
            }
            encodeComposite(buffer, base: base, layer: texture, opacity: Float(info.opacity), mode: info.blendMode, into: target)
            swap(&base, &target)
        }
        buffer.commit()
        displayTexture = base
        return base
    }

    /// Puts the composite on screen with the zoom/rotate/pan transform (canvas pixels -> drawable pixels).
    func present(to pass: MTLRenderPassDescriptor, drawable: MTLDrawable, drawableSize: CGSize, transform t: CGAffineTransform) {
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var uniforms: [SIMD2<Float>] = [
            SIMD2(Float(t.a), Float(t.b)), SIMD2(Float(t.c), Float(t.d)), SIMD2(Float(t.tx), Float(t.ty)),
            SIMD2(Float(drawableSize.width), Float(drawableSize.height)), SIMD2(Float(width), Float(height)), SIMD2(0, 0)
        ]
        encoder.setRenderPipelineState(presentPipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<SIMD2<Float>>.stride * uniforms.count, index: 0)
        encoder.setFragmentTexture(displayTexture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    // MARK: - Encoders

    private func encodeStamps(_ buffer: MTLCommandBuffer, _ stamps: [Stamp], brush: Brush, color: SIMD4<Float>, grainOffset: SIMD2<Float>, into target: MTLTexture) {
        guard !stamps.isEmpty,
              let stampBuffer = device.makeBuffer(bytes: stamps, length: MemoryLayout<Stamp>.stride * stamps.count, options: .storageModeShared) else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .load
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        struct Uniforms {
            var canvasSize: SIMD2<Float>
            var grainOffset: SIMD2<Float>
            var color: SIMD4<Float>
            var grainScale: Float
            var grainDepth: Float
            var pad0: Float = 0
            var pad1: Float = 0
        }
        var uniforms = Uniforms(canvasSize: SIMD2(Float(width), Float(height)), grainOffset: grainOffset, color: color,
                                grainScale: Float(brush.grainScale), grainDepth: brush.grainPNG == nil ? 0 : Float(brush.grainDepth))
        encoder.setRenderPipelineState(stampPipeline)
        encoder.setVertexBuffer(stampBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentTexture(shapeTexture(for: brush), index: 0)
        encoder.setFragmentTexture(grainTexture(for: brush), index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: stamps.count)
        encoder.endEncoding()
    }

    private func encodeCommit(_ buffer: MTLCommandBuffer, into target: MTLTexture, opacity: Float, eraser: Bool, alphaLocked: Bool) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .load
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var uniforms = SIMD4<Float>(opacity, 0, 0, 0)
        encoder.setRenderPipelineState(eraser ? commitErase : (alphaLocked ? commitAlphaLock : commitNormal))
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.setFragmentTexture(strokeTexture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func encodeComposite(_ buffer: MTLCommandBuffer, base: MTLTexture, layer: MTLTexture, opacity: Float, mode: LayerBlendMode, into target: MTLTexture) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        struct Uniforms { var opacity: Float; var blendMode: Int32; var pad0: Int32 = 0; var pad1: Int32 = 0 }
        var uniforms = Uniforms(opacity: opacity, blendMode: Int32(mode.rawValue))
        encoder.setRenderPipelineState(compositePipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(base, index: 0)
        encoder.setFragmentTexture(layer, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func encodeBlit(_ buffer: MTLCommandBuffer, _ from: MTLTexture, _ to: MTLTexture) {
        guard let blit = buffer.makeBlitCommandEncoder() else { return }
        blit.copy(from: from, to: to)
        blit.endEncoding()
    }

    private func blit(_ from: MTLTexture, _ to: MTLTexture) {
        guard let buffer = queue.makeCommandBuffer() else { return }
        encodeBlit(buffer, from, to)
        buffer.commit()
        buffer.waitUntilCompleted()
    }

    // MARK: - Brush textures

    private func shapeTexture(for brush: Brush) -> MTLTexture {
        let key = "shape-\(brush.id.uuidString)-\(brush.hardness)-\(brush.shapePNG?.count ?? 0)"
        if let cached = tipCache[key] { return cached }
        let png = brush.shapePNG ?? BrushShapes.roundTipPNG(hardness: brush.hardness)
        let texture = png.flatMap(grayTexture) ?? whiteGrain
        tipCache[key] = texture
        return texture
    }

    private func grainTexture(for brush: Brush) -> MTLTexture {
        guard let png = brush.grainPNG else { return whiteGrain }
        let key = "grain-\(brush.id.uuidString)-\(png.count)"
        if let cached = tipCache[key] { return cached }
        let texture = grayTexture(png) ?? whiteGrain
        tipCache[key] = texture
        return texture
    }

    private func grayTexture(_ png: Data) -> MTLTexture? {
        guard let image = BrushShapes.cgImage(fromPNG: png) else { return nil }
        let w = image.width, h = image.height
        var gray = [UInt8](repeating: 0, count: w * h)
        guard let context = CGContext(data: &gray, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: w, height: h, mipmapped: false)
        descriptor.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: gray, bytesPerRow: w)
        return texture
    }

    // MARK: - Pixels in and out

    private func clampedRegion(_ rect: CGRect) -> MTLRegion {
        let r = rect.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !r.isNull, r.width > 0, r.height > 0 else { return MTLRegionMake2D(0, 0, 0, 0) }
        return MTLRegionMake2D(Int(r.minX), Int(r.minY), Int(r.width), Int(r.height))
    }

    func read(_ texture: MTLTexture, _ region: MTLRegion) -> Data {
        var data = Data(count: region.size.width * region.size.height * 4)
        data.withUnsafeMutableBytes { raw in
            texture.getBytes(raw.baseAddress!, bytesPerRow: region.size.width * 4, from: region, mipmapLevel: 0)
        }
        return data
    }

    /// Premultiplied RGBA bytes of `image`, scaled to fill width x height.
    static func rgbaBytes(_ image: CGImage, width: Int, height: Int) -> Data? {
        var data = Data(count: width * height * 4)
        let ok = data.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? data : nil
    }

    static func cgImage(rgba: Data, width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: rgba as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    func layerPNG(_ id: UUID) -> Data? {
        guard let texture = layers[id],
              let image = Self.cgImage(rgba: read(texture, MTLRegionMake2D(0, 0, width, height)), width: width, height: height) else { return nil }
        return BitmapExport.pngData(image)
    }

    func loadLayer(_ id: UUID, png: Data?) {
        ensureLayer(id)
        guard let png, let texture = layers[id], let image = BrushShapes.cgImage(fromPNG: png),
              let bytes = Self.rgbaBytes(image, width: width, height: height) else { return }
        bytes.withUnsafeBytes { raw in
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: raw.baseAddress!, bytesPerRow: width * 4)
        }
    }

    /// A flattened picture of the stack, for PNG/PDF export and thumbnails.
    func flattened(stack: LayerStack, paper: Bool = true, includeReference: Bool = true) -> CGImage? {
        let texture = composite(stack: stack, strokeOpacity: 1, paper: paper, includeReference: includeReference, includeStroke: false)
        finish()
        return Self.cgImage(rgba: read(texture, MTLRegionMake2D(0, 0, width, height)), width: width, height: height)
    }

    /// Color under a canvas point in the last composite (eyedropper).
    func sampleColor(at point: CGPoint) -> HSBColor? {
        finish()
        let x = Int(point.x), y = Int(point.y)
        guard x >= 0, y >= 0, x < width, y < height else { return nil }
        let bytes = [UInt8](read(displayTexture, MTLRegionMake2D(x, y, 1, 1)))
        let a = Double(bytes[3]) / 255
        guard a > 0 else { return nil }
        return HSBColor(r: Double(bytes[0]) / 255 / a, g: Double(bytes[1]) / 255 / a, b: Double(bytes[2]) / 255 / a)
    }

    /// Waits for queued GPU work, before reading pixels on the CPU.
    func finish() {
        guard let buffer = queue.makeCommandBuffer() else { return }
        buffer.commit()
        buffer.waitUntilCompleted()
    }
}
