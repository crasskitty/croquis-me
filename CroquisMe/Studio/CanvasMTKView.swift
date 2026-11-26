import MetalKit
import SwiftUI
import UIKit

/// The drawing surface: Apple Pencil (and optionally a finger) paints; two fingers pinch, rotate and pan;
/// a two-finger tap undoes and a three-finger tap redoes.
final class CanvasMTKView: MTKView, UIGestureRecognizerDelegate {
    weak var controller: StudioController?
    /// Canvas pixels -> view points.
    private(set) var canvasTransform: CGAffineTransform = .identity
    private var hasFitted = false
    private var drawingTouch: UITouch?

    init(controller: StudioController) {
        self.controller = controller
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0.86, green: 0.84, blue: 0.81, alpha: 1)
        isPaused = true
        enableSetNeedsDisplay = true
        preferredFramesPerSecond = 120
        isMultipleTouchEnabled = true
        backgroundColor = UIColor(white: 0.86, alpha: 1)
        controller.attach(drawablePixelFormat: colorPixelFormat, device: device)
        controller.requestDisplay = { [weak self] in self?.setNeedsDisplay() }
        installGestures()
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: - Transform

    override func layoutSubviews() {
        super.layoutSubviews()
        if !hasFitted, bounds.width > 0 { fitToScreen() }
    }

    func fitToScreen() {
        let canvas = CGSize(width: StudioDocument.canvasWidth, height: StudioDocument.canvasHeight)
        let scale = min(bounds.width / canvas.width, bounds.height / canvas.height) * 0.94
        canvasTransform = CGAffineTransform(translationX: (bounds.width - canvas.width * scale) / 2, y: (bounds.height - canvas.height * scale) / 2)
            .scaledBy(x: scale, y: scale)
        hasFitted = true
        setNeedsDisplay()
    }

    private func canvasPoint(_ viewPoint: CGPoint) -> CGPoint { viewPoint.applying(canvasTransform.inverted()) }

    private var canvasRotation: CGFloat { atan2(canvasTransform.b, canvasTransform.a) }

    // MARK: - Drawing

    override func draw(_ rect: CGRect) {
        guard let controller, let canvas = controller.canvas, let drawable = currentDrawable, let pass = currentRenderPassDescriptor else { return }
        controller.renderComposite()
        let pixels = canvasTransform.concatenating(CGAffineTransform(scaleX: contentScaleFactor, y: contentScaleFactor))
        canvas.present(to: pass, drawable: drawable, drawableSize: drawableSize, transform: pixels)
    }

    private func sample(_ touch: UITouch) -> StrokeSample {
        let isPencil = touch.type == .pencil
        let pressure: Double = isPencil && touch.maximumPossibleForce > 0 ? Double(touch.force / touch.maximumPossibleForce) : 0.75
        return StrokeSample(
            point: canvasPoint(touch.preciseLocation(in: self)),
            pressure: pressure,
            altitude: isPencil ? Double(touch.altitudeAngle) : .pi / 2,
            azimuth: isPencil ? Double(touch.azimuthAngle(in: self) - canvasRotation) : 0,
            time: touch.timestamp)
    }

    private func acceptsForDrawing(_ touch: UITouch) -> Bool {
        touch.type == .pencil || (controller?.fingerDrawing ?? false) && touch.type == .direct
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard drawingTouch == nil, let controller, let touch = touches.first(where: acceptsForDrawing) else { return }
        if controller.tool == .eyedropper {
            controller.pickColor(at: canvasPoint(touch.location(in: self)))
            return
        }
        drawingTouch = touch
        controller.beginStroke(sample(touch))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = drawingTouch, touches.contains(touch), let controller else { return }
        let coalesced = event?.coalescedTouches(for: touch) ?? [touch]
        let predicted = event?.predictedTouches(for: touch) ?? []
        controller.continueStroke(coalesced.map(sample), predicted: predicted.map(sample))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = drawingTouch, touches.contains(touch), let controller else { return }
        if let coalesced = event?.coalescedTouches(for: touch), !coalesced.isEmpty { controller.continueStroke(coalesced.map(sample), predicted: []) }
        controller.endStroke()
        drawingTouch = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = drawingTouch, touches.contains(touch) else { return }
        controller?.cancelStroke()
        drawingTouch = nil
    }

    // MARK: - Gestures

    private func installGestures() {
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        let rotate = UIRotationGestureRecognizer(target: self, action: #selector(handleRotate(_:)))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.minimumNumberOfTouches = 2
        pan.maximumNumberOfTouches = 2
        let undoTap = UITapGestureRecognizer(target: self, action: #selector(handleUndoTap))
        undoTap.numberOfTouchesRequired = 2
        let redoTap = UITapGestureRecognizer(target: self, action: #selector(handleRedoTap))
        redoTap.numberOfTouchesRequired = 3
        for recognizer in [pinch, rotate, pan, undoTap, redoTap] as [UIGestureRecognizer] {
            recognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        !(g is UITapGestureRecognizer) && !(other is UITapGestureRecognizer)
    }

    private func cancelFingerStroke() {
        if let touch = drawingTouch, touch.type == .direct {
            controller?.cancelStroke()
            drawingTouch = nil
        }
    }

    private func apply(_ t: CGAffineTransform, around point: CGPoint) {
        let around = CGAffineTransform(translationX: -point.x, y: -point.y).concatenating(t).concatenating(CGAffineTransform(translationX: point.x, y: point.y))
        canvasTransform = canvasTransform.concatenating(around)
        setNeedsDisplay()
    }

    @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
        cancelFingerStroke()
        guard g.state == .changed || g.state == .began else { return }
        let current = hypot(canvasTransform.a, canvasTransform.b)
        let scale = min(max(g.scale, 0.2 / current), 12 / current)
        apply(CGAffineTransform(scaleX: scale, y: scale), around: g.location(in: self))
        g.scale = 1
    }

    @objc private func handleRotate(_ g: UIRotationGestureRecognizer) {
        cancelFingerStroke()
        guard g.state == .changed || g.state == .began else { return }
        apply(CGAffineTransform(rotationAngle: g.rotation), around: g.location(in: self))
        g.rotation = 0
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        cancelFingerStroke()
        let translation = g.translation(in: self)
        canvasTransform = canvasTransform.concatenating(CGAffineTransform(translationX: translation.x, y: translation.y))
        g.setTranslation(.zero, in: self)
        setNeedsDisplay()
    }

    @objc private func handleUndoTap() { cancelFingerStroke(); controller?.undoLast() }
    @objc private func handleRedoTap() { cancelFingerStroke(); controller?.redoLast() }
}

struct CanvasRepresentable: UIViewRepresentable {
    @ObservedObject var controller: StudioController
    var fitToken: Int

    final class Coordinator { var lastFitToken = 0 }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> CanvasMTKView { CanvasMTKView(controller: controller) }

    func updateUIView(_ view: CanvasMTKView, context: Context) {
        if context.coordinator.lastFitToken != fitToken {
            context.coordinator.lastFitToken = fitToken
            view.fitToScreen()
        }
        view.setNeedsDisplay()
    }
}
