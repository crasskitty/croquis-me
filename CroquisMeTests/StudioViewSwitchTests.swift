import Metal
import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import CroquisMe

/// Front and back are two layer stacks. The drawing screen has to show a switch
/// outside the navigation bar, because iPad drops a principal toolbar item.
private enum StudioSwitchTestError: Error { case missingControl }

@MainActor
final class StudioViewSwitchTests: XCTestCase {
    func testBackStrokeDoesNotReplaceFront() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal device") }
        let controller = StudioController(documentData: nil)
        controller.attach(drawablePixelFormat: .bgra8Unorm, device: device)
        XCTAssertEqual(controller.view, .front)

        var pen = BrushPresets.technicalPen
        pen.size = 64
        pen.opacity = 1
        pen.flow = 1
        pen.pressureSize = 0
        pen.streamline = 0
        controller.brush = pen
        controller.color = HSBColor(hue: 0, saturation: 1, brightness: 1)

        let frontLayer = controller.stack.activeLayerID
        paint(controller, y: 500)
        let frontRed = redness(controller, x: 400, y: 500)
        XCTAssertGreaterThan(frontRed, 0.5, "A stroke on Front should mark the front stack")

        controller.switchView(to: .back)
        XCTAssertEqual(controller.view, .back)
        XCTAssertNotEqual(controller.stack.activeLayerID, frontLayer)
        XCTAssertLessThan(redness(controller, x: 400, y: 500), 0.2, "Back opens empty of the front stroke")

        paint(controller, y: 900)
        XCTAssertGreaterThan(redness(controller, x: 400, y: 900), 0.5)

        controller.switchView(to: .front)
        XCTAssertEqual(controller.view, .front)
        XCTAssertEqual(controller.stack.activeLayerID, frontLayer)
        XCTAssertGreaterThan(redness(controller, x: 400, y: 500), 0.5, "Returning to Front keeps the front stroke")
        XCTAssertLessThan(redness(controller, x: 400, y: 900), 0.2, "The back stroke stays off the front stack")

        controller.switchView(to: .back)
        XCTAssertGreaterThan(redness(controller, x: 400, y: 900), 0.5, "Returning to Back keeps the back stroke")
        XCTAssertLessThan(redness(controller, x: 400, y: 500), 0.2)
    }

    func testFigureViewControlSitsOutsideTheNavigationBar() throws {
        let container = try ModelContainer(
            for: Croquis.self, Design.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let croquis = Croquis(name: "Test")
        context.insert(croquis)
        let design = Design(name: "Design 1", croquis: croquis)
        context.insert(design)

        let host = UIHostingController(rootView: NavigationStack {
            StudioView(design: design)
        }.modelContainer(container))
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window: UIWindow
        if let scene {
            window = UIWindow(windowScene: scene)
        } else {
            window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1180, height: 820))
        }
        window.frame = CGRect(x: 0, y: 0, width: 1180, height: 820)
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        let canvasSwitch = try waitForCanvasSwitch(in: window)
        XCTAssertFalse(isInNavigationBar(canvasSwitch), "The canvas switch must not live only in the navigation bar")
        XCTAssertFalse(canvasSwitch.isHidden)
        XCTAssertGreaterThan(canvasSwitch.alpha, 0.9)
        let frame = canvasSwitch.convert(canvasSwitch.bounds, to: window)
        XCTAssertTrue(window.bounds.contains(CGPoint(x: frame.midX, y: frame.midY)))
        XCTAssertEqual(canvasSwitch.titleForSegment(at: 0), "Front")
        XCTAssertEqual(canvasSwitch.titleForSegment(at: 1), "Back")
        XCTAssertEqual(canvasSwitch.selectedSegmentIndex, 0)
        XCTAssertLessThan(frame.minY, 160, "The switch sits on the top edge of the canvas, not under the tools menu. Frame: \(frame)")
        XCTAssertGreaterThan(frame.width, 180)
        XCTAssertEqual(frontBackControls(in: window).count, 1, "Front | Back is on the canvas, not also in the toolbar")

        canvasSwitch.selectedSegmentIndex = 1
        canvasSwitch.sendActions(for: .valueChanged)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        host.view.layoutIfNeeded()
        let onBack = try waitForCanvasSwitch(in: window)
        XCTAssertEqual(onBack.selectedSegmentIndex, 1, "Tapping Back selects the back stack")

        onBack.selectedSegmentIndex = 0
        onBack.sendActions(for: .valueChanged)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        host.view.layoutIfNeeded()
        XCTAssertEqual(try waitForCanvasSwitch(in: window).selectedSegmentIndex, 0, "Tapping Front returns to the front stack")
    }

    private func paint(_ controller: StudioController, y: CGFloat) {
        var samples: [StrokeSample] = []
        for i in 0..<24 {
            samples.append(StrokeSample(
                point: CGPoint(x: 280 + CGFloat(i) * 12, y: y),
                pressure: 1, altitude: .pi / 2, azimuth: 0, time: Double(i) * 0.016))
        }
        controller.beginStroke(samples[0])
        controller.continueStroke(Array(samples.dropFirst()), predicted: [])
        controller.endStroke()
    }

    private func redness(_ controller: StudioController, x: CGFloat, y: CGFloat) -> Double {
        controller.renderComposite()
        var peak = 0.0
        for dy in -8...8 {
            for dx in -8...8 {
                guard let color = controller.canvas?.sampleColor(at: CGPoint(x: x + CGFloat(dx), y: y + CGFloat(dy))) else { continue }
                peak = max(peak, color.rgb.r * color.saturation)
            }
        }
        return peak
    }

    /// SwiftUI does not copy `accessibilityIdentifier` onto the underlying segmented control.
    private func waitForCanvasSwitch(in window: UIWindow) throws -> UISegmentedControl {
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline {
            window.layoutIfNeeded()
            if let control = frontBackControls(in: window).filter({ !isInNavigationBar($0) }).max(by: { $0.bounds.width < $1.bounds.width }) {
                return control
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTFail("No Front | Back control outside the navigation bar")
        throw StudioSwitchTestError.missingControl
    }

    private func frontBackControls(in window: UIWindow) -> [UISegmentedControl] {
        descendants(of: window).compactMap { $0 as? UISegmentedControl }.filter { control in
            control.numberOfSegments == 2
                && control.titleForSegment(at: 0) == "Front"
                && control.titleForSegment(at: 1) == "Back"
        }
    }

    private func descendants(of view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap(descendants(of:))
    }

    private func isInNavigationBar(_ view: UIView) -> Bool {
        var current: UIView? = view
        while let node = current {
            if node is UINavigationBar { return true }
            current = node.superview
        }
        return false
    }
}
