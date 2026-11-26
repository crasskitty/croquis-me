import Combine
import CoreGraphics
import Foundation
import Metal

enum StudioTool: String {
    case brush, eraser, eyedropper
}

/// One undo step for a view. Layer structure changes keep the pixels of layers they remove.
final class UndoStep {
    enum Kind {
        case pixels(PixelPatch)
        case structure(before: LayerStack, after: LayerStack)
        case compound([UndoStep])
    }

    let kind: Kind
    /// Raw RGBA of layers that exist on only one side of a structure change, filled in as needed.
    var savedPixels: [UUID: Data] = [:]

    init(_ kind: Kind) { self.kind = kind }
}

/// Owns the document, the GPU canvas, the current brush and color, and undo. The UI talks only to this.
final class StudioController: ObservableObject {
    @Published var view: FigureView = .front
    @Published private(set) var stack: LayerStack
    @Published var tool: StudioTool = .brush
    @Published var brush: Brush = BrushPresets.fineliner
    @Published var eraserBrush: Brush = BrushPresets.eraser
    @Published var color = HSBColor(hue: 0.02, saturation: 0.1, brightness: 0.12)
    @Published var fingerDrawing = false
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published var hasUnsavedChanges = false

    private(set) var document: StudioDocument
    private(set) var canvas: MetalCanvas?
    private var undo: [FigureView: [UndoStep]] = [:]
    private var redo: [FigureView: [UndoStep]] = [:]
    private var engine: StrokeEngine?
    private var strokeSeed: UInt64 = 1
    static let undoLimit = 40

    /// Draws the croquis reference for a view: (view, use AI image) -> picture at canvas size.
    var referenceProvider: ((FigureView, Bool) -> CGImage?)?
    /// Asks the canvas view to redraw.
    var requestDisplay: (() -> Void)?

    init(documentData: Data?) {
        let loaded = documentData.flatMap { try? StudioDocument.decode($0) } ?? StudioDocument.empty()
        document = loaded
        stack = loaded.stack(.front)
    }

    var activeBrush: Brush { tool == .eraser ? eraserBrush : brush }

    func attach(drawablePixelFormat: MTLPixelFormat, device: MTLDevice?) {
        guard canvas == nil else { return }
        canvas = MetalCanvas(width: StudioDocument.canvasWidth, height: StudioDocument.canvasHeight, drawablePixelFormat: drawablePixelFormat, device: device)
        loadView(view)
    }

    // MARK: - Views

    private func loadView(_ newView: FigureView) {
        guard let canvas else { return }
        canvas.removeAllLayers()
        stack = document.stack(newView)
        for layer in stack.layers { canvas.loadLayer(layer.id, png: document.layerPNGs[StudioDocument.key(newView, layer.id)]) }
        refreshReference()
        updateUndoFlags()
        requestDisplay?()
    }

    private func storeCurrentView() {
        guard let canvas else { return }
        document.setStack(stack, for: view)
        for layer in stack.layers {
            if let png = canvas.layerPNG(layer.id) { document.layerPNGs[StudioDocument.key(view, layer.id)] = png }
        }
        // Drop PNGs of layers that no longer exist in this view.
        let keep = Set(stack.layers.map { StudioDocument.key(view, $0.id) })
        for key in document.layerPNGs.keys where key.hasPrefix("\(view.rawValue)/") && !keep.contains(key) { document.layerPNGs[key] = nil }
    }

    func switchView(to newView: FigureView) {
        guard newView != view else { return }
        storeCurrentView()
        view = newView
        loadView(newView)
    }

    func refreshReference() {
        canvas?.setReference(referenceProvider?(view, stack.referenceUsesAI))
        requestDisplay?()
    }

    // MARK: - Saving

    /// The whole document (both views) as `.croquisme` data.
    func save() -> Data? {
        storeCurrentView()
        hasUnsavedChanges = false
        return try? document.encoded()
    }

    func flattened(_ which: FigureView? = nil, includeReference: Bool = true, paper: Bool = true) -> CGImage? {
        let target = which ?? view
        if target == view { return canvas?.flattened(stack: stack, paper: paper, includeReference: includeReference) }
        // Render the other view through a temporary switch, then come back.
        let original = view
        switchView(to: target)
        let image = canvas?.flattened(stack: stack, paper: paper, includeReference: includeReference)
        switchView(to: original)
        return image
    }

    // MARK: - Strokes

    func beginStroke(_ sample: StrokeSample) {
        guard let canvas, let layer = stack.activeLayer, layer.isVisible, !layer.isLocked else { return }
        strokeSeed &+= 1
        let brush = activeBrush
        engine = StrokeEngine(brush: brush, seed: strokeSeed)
        let rgb = color.rgb
        canvas.beginStroke(MetalCanvas.ActiveStroke(
            layerID: layer.id, brush: brush,
            color: SIMD4(Float(rgb.r), Float(rgb.g), Float(rgb.b), 1),
            isEraser: tool == .eraser,
            grainOffset: brush.grainMovesWithStroke ? SIMD2(Float(-sample.point.x), Float(-sample.point.y)) : .zero))
        continueStroke([sample], predicted: [])
    }

    func continueStroke(_ samples: [StrokeSample], predicted: [StrokeSample]) {
        guard let canvas, var engine else { return }
        for sample in samples { engine.add(sample) }
        let fresh = Array(engine.stamps[engine.drawnCount...])
        canvas.drawStrokeStamps(fresh, redraw: false)
        engine.drawnCount = engine.stamps.count
        canvas.predictedStamps = predicted.isEmpty ? [] : engine.predictedStamps(predicted)
        self.engine = engine
        requestDisplay?()
    }

    func endStroke() {
        guard let canvas, var engine, let layer = stack.activeLayer else { cancelStroke(); return }
        let countBefore = engine.drawnCount
        engine.finish()
        if engine.needsFullRedraw {
            canvas.drawStrokeStamps(engine.stamps, redraw: true)
        } else {
            canvas.drawStrokeStamps(Array(engine.stamps[countBefore...]), redraw: false)
        }
        canvas.predictedStamps = []
        if let patch = canvas.commitStroke(bounds: engine.bounds, opacity: Float(activeBrush.opacity), alphaLocked: layer.alphaLocked) {
            push(UndoStep(.pixels(patch)))
        }
        self.engine = nil
        if tool == .brush { rememberColor() }
        requestDisplay?()
    }

    func cancelStroke() {
        engine = nil
        canvas?.cancelStroke()
        requestDisplay?()
    }

    var isStroking: Bool { engine != nil }

    /// Called every frame by the canvas view.
    func renderComposite() {
        canvas?.composite(stack: stack, strokeOpacity: Float(activeBrush.opacity))
    }

    func pickColor(at point: CGPoint) {
        renderComposite()
        if let picked = canvas?.sampleColor(at: point) { color = picked }
        tool = .brush
    }

    var colorUsed: ((HSBColor) -> Void)?
    private func rememberColor() { colorUsed?(color) }

    // MARK: - Layers

    private func changeStack(_ mutate: (inout LayerStack) -> Void) {
        let before = stack
        var after = stack
        mutate(&after)
        guard after != before else { return }
        stack = after
        push(UndoStep(.structure(before: before, after: after)))
        requestDisplay?()
    }

    /// Property changes that should not each make an undo step (opacity slider drags).
    func setLayerOpacity(_ id: UUID, _ opacity: Double) {
        guard let index = stack.index(of: id) else { return }
        stack.layers[index].opacity = opacity
        hasUnsavedChanges = true
        requestDisplay?()
    }

    func setReference(show: Bool? = nil, opacity: Double? = nil, useAI: Bool? = nil) {
        if let show { stack.showReference = show }
        if let opacity { stack.referenceOpacity = opacity }
        if let useAI { stack.referenceUsesAI = useAI; refreshReference() }
        hasUnsavedChanges = true
        requestDisplay?()
    }

    func selectLayer(_ id: UUID) { stack.activeLayerID = id }

    func addLayer() {
        let layer = LayerInfo(name: "Layer \(stack.layers.count + 1)")
        canvas?.ensureLayer(layer.id)
        changeStack { s in
            let insertAt = (s.activeIndex.map { $0 + 1 }) ?? s.layers.count
            s.layers.insert(layer, at: insertAt)
            s.activeLayerID = layer.id
        }
    }

    func deleteLayer(_ id: UUID) {
        guard stack.layers.count > 1 else { return }
        changeStack { s in
            guard let index = s.index(of: id) else { return }
            s.layers.remove(at: index)
            if s.activeLayerID == id { s.activeLayerID = s.layers[max(0, index - 1)].id }
        }
        // The texture stays until the undo step is dropped; it is hidden because it left the stack.
    }

    func duplicateLayer(_ id: UUID) {
        guard let index = stack.index(of: id) else { return }
        var copy = stack.layers[index]
        copy.id = UUID()
        copy.name += " copy"
        canvas?.duplicateLayer(id, as: copy.id)
        changeStack { s in
            s.layers.insert(copy, at: index + 1)
            s.activeLayerID = copy.id
        }
    }

    /// Moves a layer up (positive) or down (negative) in the stack.
    func moveLayer(_ id: UUID, by offset: Int) {
        changeStack { s in
            guard let index = s.index(of: id) else { return }
            let target = min(max(index + offset, 0), s.layers.count - 1)
            guard target != index else { return }
            let layer = s.layers.remove(at: index)
            s.layers.insert(layer, at: target)
        }
    }

    /// For the layer list, which shows the top layer first: moves to a position counted from the top.
    func moveLayer(_ id: UUID, toTopIndex topIndex: Int) {
        guard let index = stack.index(of: id) else { return }
        let target = stack.layers.count - 1 - min(max(topIndex, 0), stack.layers.count - 1)
        moveLayer(id, by: target - index)
    }

    func updateLayer(_ id: UUID, _ change: (inout LayerInfo) -> Void) {
        changeStack { s in
            guard let index = s.index(of: id) else { return }
            change(&s.layers[index])
        }
    }

    func clearLayer(_ id: UUID) {
        guard let patch = canvas?.clearLayer(id) else { return }
        push(UndoStep(.pixels(patch)))
        requestDisplay?()
    }

    func mergeDown(_ id: UUID) {
        guard let index = stack.index(of: id), index > 0, let canvas else { return }
        let upper = stack.layers[index], lower = stack.layers[index - 1]
        guard let patch = canvas.mergeDown(upper: upper, into: lower.id) else { return }
        let before = stack
        stack.layers.remove(at: index)
        stack.activeLayerID = lower.id
        push(UndoStep(.compound([UndoStep(.pixels(patch)), UndoStep(.structure(before: before, after: stack))])))
        requestDisplay?()
    }

    // MARK: - Undo

    private func push(_ step: UndoStep) {
        undo[view, default: []].append(step)
        if undo[view]!.count > Self.undoLimit { undo[view]!.removeFirst() }
        redo[view] = []
        hasUnsavedChanges = true
        updateUndoFlags()
    }

    func undoLast() {
        guard !isStroking, let step = undo[view]?.popLast() else { return }
        apply(step, backwards: true)
        redo[view, default: []].append(step)
        updateUndoFlags()
    }

    func redoLast() {
        guard !isStroking, let step = redo[view]?.popLast() else { return }
        apply(step, backwards: false)
        undo[view, default: []].append(step)
        updateUndoFlags()
    }

    private func apply(_ step: UndoStep, backwards: Bool) {
        guard let canvas else { return }
        switch step.kind {
        case .pixels(let patch):
            canvas.apply(patch, useBefore: backwards)
        case .structure(let before, let after):
            let target = backwards ? before : after
            for layer in target.layers where canvas.layers[layer.id] == nil {
                canvas.ensureLayer(layer.id)
                if let saved = step.savedPixels[layer.id] {
                    canvas.apply(PixelPatch(layerID: layer.id, region: MTLRegionMake2D(0, 0, canvas.width, canvas.height), before: saved, after: saved), useBefore: true)
                }
            }
            stack = target
        case .compound(let steps):
            for inner in (backwards ? steps.reversed() : steps) { apply(inner, backwards: backwards) }
        }
        hasUnsavedChanges = true
        requestDisplay?()
    }

    private func updateUndoFlags() {
        canUndo = !(undo[view]?.isEmpty ?? true)
        canRedo = !(redo[view]?.isEmpty ?? true)
    }
}
