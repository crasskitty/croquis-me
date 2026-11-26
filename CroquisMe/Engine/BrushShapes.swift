import CoreGraphics
import Foundation
import ImageIO

/// Makes the built-in tip and grain images, and normalizes imported ones.
/// Every brush image is stored as an 8-bit grayscale PNG where white is ink.
enum BrushShapes {
    static func grayPNG(width: Int, height: Int, pixel: (Int, Int) -> Double) -> Data? {
        var bytes = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                bytes[y * width + x] = UInt8(max(0, min(255, (pixel(x, y) * 255).rounded())))
            }
        }
        return grayPNG(bytes: bytes, width: width, height: height)
    }

    static func grayPNG(bytes: [UInt8], width: Int, height: Int) -> Data? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return BitmapExport.pngData(image)
    }

    static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(max((x - a) / max(b - a, 0.0001), 0), 1)
        return t * t * (3 - 2 * t)
    }

    static func roundTipPNG(hardness: Double, size: Int = 128) -> Data? {
        let r = Double(size) / 2
        return grayPNG(width: size, height: size) { x, y in
            let d = hypot(Double(x) + 0.5 - r, Double(y) + 0.5 - r) / r
            return 1 - smoothstep(min(hardness, 0.98), 1, d)
        }
    }

    /// Deterministic pseudo-random numbers, so built-in brushes look the same every launch.
    struct SeededRandom {
        var state: UInt64
        init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53)
        }
    }

    /// Tileable value noise in 0...1.
    static func tileNoise(size: Int, cells: Int, seed: UInt64) -> [Double] {
        var random = SeededRandom(seed: seed)
        let lattice = (0..<(cells * cells)).map { _ in random.next() }
        var out = [Double](repeating: 0, count: size * size)
        for y in 0..<size {
            for x in 0..<size {
                let fx = Double(x) / Double(size) * Double(cells), fy = Double(y) / Double(size) * Double(cells)
                let x0 = Int(fx) % cells, y0 = Int(fy) % cells
                let x1 = (x0 + 1) % cells, y1 = (y0 + 1) % cells
                let tx = smoothstep(0, 1, fx - floor(fx)), ty = smoothstep(0, 1, fy - floor(fy))
                let a = lattice[y0 * cells + x0], b = lattice[y0 * cells + x1]
                let c = lattice[y1 * cells + x0], d = lattice[y1 * cells + x1]
                out[y * size + x] = (a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty
            }
        }
        return out
    }

    static func paperGrainPNG(seed: UInt64, size: Int = 256) -> Data? {
        let coarse = tileNoise(size: size, cells: 16, seed: seed)
        let fine = tileNoise(size: size, cells: 64, seed: seed &+ 1)
        let finest = tileNoise(size: size, cells: 128, seed: seed &+ 2)
        return grayPNG(width: size, height: size) { x, y in
            let i = y * size + x
            let v = coarse[i] * 0.3 + fine[i] * 0.4 + finest[i] * 0.3
            return smoothstep(0.25, 0.75, v)
        }
    }

    static func canvasGrainPNG(size: Int = 128) -> Data? {
        grayPNG(width: size, height: size) { x, y in
            let warp = 0.5 + 0.5 * sin(Double(x) / Double(size) * .pi * 16)
            let weft = 0.5 + 0.5 * sin(Double(y) / Double(size) * .pi * 16)
            return 0.55 + 0.45 * ((x / 8 + y / 8) % 2 == 0 ? warp : weft)
        }
    }

    static func bristleTipPNG(seed: UInt64, size: Int = 128) -> Data? {
        var random = SeededRandom(seed: seed)
        let bristles = (0..<70).map { _ -> (Double, Double, Double, Double) in
            let angle = random.next() * 2 * .pi, radius = sqrt(random.next()) * 0.42
            return (0.5 + cos(angle) * radius, 0.5 + sin(angle) * radius * 0.8, 0.03 + random.next() * 0.05, 0.5 + random.next() * 0.5)
        }
        return grayPNG(width: size, height: size) { x, y in
            let px = (Double(x) + 0.5) / Double(size), py = (Double(y) + 0.5) / Double(size)
            var value = 0.0
            for b in bristles {
                let d = hypot(px - b.0, py - b.1) / b.2
                value = max(value, (1 - smoothstep(0.5, 1, d)) * b.3)
            }
            return value
        }
    }

    static func chalkTipPNG(seed: UInt64, size: Int = 128) -> Data? {
        let noise = tileNoise(size: size, cells: 24, seed: seed)
        let r = Double(size) / 2
        return grayPNG(width: size, height: size) { x, y in
            let d = hypot(Double(x) + 0.5 - r, Double(y) + 0.5 - r) / r
            let edge = 1 - smoothstep(0.55, 1, d + (noise[y * size + x] - 0.5) * 0.5)
            return edge * smoothstep(0.3, 0.6, noise[(y * 7 % size) * size + (x * 5 % size)])
        }
    }

    /// Rows of knit "V" stitches, for stamping a stockinette texture.
    static func knitTipPNG(size: Int = 128) -> Data? {
        grayPNG(width: size, height: size) { x, y in
            let cell = Double(size) / 4
            let cx = Double(x).truncatingRemainder(dividingBy: cell) / cell - 0.5
            let cy = Double(y).truncatingRemainder(dividingBy: cell) / cell
            let leg = abs(abs(cx) - (0.5 - cy) * 0.45) // two slanted legs meeting at the bottom
            let ink = 1 - smoothstep(0.06, 0.14, leg)
            let r = hypot(Double(x) / Double(size) - 0.5, Double(y) / Double(size) - 0.5) * 2
            return ink * (1 - smoothstep(0.85, 1, r))
        }
    }

    /// Turns any picture into a tip: grayscale, white = ink, at most `maxEdge` pixels.
    /// Uses transparency when the image has it; otherwise dark marks on a light background become ink.
    static func normalizedTipPNG(from image: CGImage, maxEdge: Int = 256, invertLuminance: Bool? = nil) -> Data? {
        let scale = min(1, Double(maxEdge) / Double(max(image.width, image.height)))
        let width = max(1, Int(Double(image.width) * scale)), height = max(1, Int(Double(image.height) * scale))
        // Draw onto RGBA to read both color and alpha.
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &rgba, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var minAlpha = 255, maxAlpha = 0, lumSum = 0.0
        for i in 0..<(width * height) {
            let a = Int(rgba[i * 4 + 3])
            minAlpha = min(minAlpha, a); maxAlpha = max(maxAlpha, a)
            lumSum += (0.299 * Double(rgba[i * 4]) + 0.587 * Double(rgba[i * 4 + 1]) + 0.114 * Double(rgba[i * 4 + 2])) / 255
        }
        let usesAlpha = maxAlpha - minAlpha > 32
        let invert = invertLuminance ?? (lumSum / Double(width * height) > 0.5)
        var gray = [UInt8](repeating: 0, count: width * height)
        for i in 0..<(width * height) {
            if usesAlpha {
                gray[i] = rgba[i * 4 + 3]
            } else {
                let lum = 0.299 * Double(rgba[i * 4]) + 0.587 * Double(rgba[i * 4 + 1]) + 0.114 * Double(rgba[i * 4 + 2])
                gray[i] = UInt8(invert ? 255 - lum : lum)
            }
        }
        return grayPNG(bytes: gray, width: width, height: height)
    }

    static func cgImage(fromPNG data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
