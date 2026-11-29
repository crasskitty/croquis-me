import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import CroquisMe

/// Inches-mode height is steppers. Tapping + has to change the stored inches and the figure.
@MainActor
final class HeightEditorTests: XCTestCase {
    func testInchesStepperUpdatesHeightAndFigure() throws {
        UserDefaults.standard.set(LengthUnit.inches.rawValue, forKey: UnitPreference.key)
        let container = try ModelContainer(
            for: Croquis.self, Design.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let croquis = Croquis(name: "Height")
        var measurements = BodyMeasurements()
        measurements.height = 67
        measurements.bust = 36
        measurements.waist = 28
        measurements.fullHip = 40
        croquis.measurements = measurements
        container.mainContext.insert(croquis)
        let before = croquis.figure(.front).bounds.width

        let host = UIHostingController(rootView: BodyInputView(croquis: croquis).modelContainer(container))
        let window = makeWindow(host: host)
        pump()

        let steppers = controls(UIStepper.self, in: window)
        XCTAssertGreaterThanOrEqual(steppers.count, 2, "Feet and inches each need a stepper")
        let inches = steppers[1]
        inches.value = inches.value + inches.stepValue
        inches.sendActions(for: .valueChanged)
        pump()

        XCTAssertEqual(croquis.measurements.height ?? 0, 68, accuracy: 1e-9, "One tap on inches adds one inch")
        XCTAssertGreaterThan(before, croquis.figure(.front).bounds.width + 1, "The figure narrows when height grows and the circumferences stay put")
        XCTAssertFalse(textFields(in: window).contains { $0.text?.contains("ft") == true }, "Height is no longer a feet-and-inches text field")
    }

    func testUnsetHeightHasNoStepperYet() throws {
        UserDefaults.standard.set(LengthUnit.inches.rawValue, forKey: UnitPreference.key)
        let container = try ModelContainer(
            for: Croquis.self, Design.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let croquis = Croquis(name: "Unset")
        container.mainContext.insert(croquis)
        let host = UIHostingController(rootView: BodyInputView(croquis: croquis).modelContainer(container))
        let window = makeWindow(host: host)
        pump()

        XCTAssertTrue(controls(UIStepper.self, in: window).isEmpty, "Steppers appear after a height is set")
        XCTAssertNil(croquis.measurements.height)
        XCTAssertFalse(textFields(in: window).contains { $0.text?.contains("ft") == true })
    }

    private func makeWindow(host: UIHostingController<some View>) -> UIWindow {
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
        return window
    }

    private func pump() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
    }

    private func controls<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        var found: [T] = []
        func walk(_ view: UIView) {
            if let match = view as? T { found.append(match) }
            view.subviews.forEach(walk)
        }
        walk(root)
        return found
    }

    private func textFields(in root: UIView) -> [UITextField] { controls(UITextField.self, in: root) }
}
