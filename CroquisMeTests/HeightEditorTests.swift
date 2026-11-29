import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import CroquisMe

/// Inches-mode height is two fields. Half inches have to change the stored total and the figure.
@MainActor
final class HeightEditorTests: XCTestCase {
    func testHalfInchChoices() {
        let choices = HeightAdjust.inchChoices
        XCTAssertEqual(choices.first ?? -1, 0, accuracy: 1e-9)
        XCTAssertEqual(choices.last ?? -1, 11.5, accuracy: 1e-9)
        XCTAssertEqual(choices.count, 24, "0 through 11.5 by half inches")
        XCTAssertEqual(HeightAdjust.halfInches(from: "7.5") ?? -1, 7.5, accuracy: 1e-9)
        XCTAssertEqual(HeightAdjust.halfInches(from: "7 1/2") ?? -1, 7.5, accuracy: 1e-9)
        XCTAssertEqual(HeightAdjust.halfInches(from: "0") ?? -1, 0, accuracy: 1e-9)
        XCTAssertEqual(HeightAdjust.halfInches(from: "11.5") ?? -1, 11.5, accuracy: 1e-9)
        XCTAssertNil(HeightAdjust.halfInches(from: "7.25"))
        XCTAssertNil(HeightAdjust.halfInches(from: "12"))
        XCTAssertNil(HeightAdjust.halfInches(from: "7."))
        XCTAssertNil(HeightAdjust.halfInches(from: "7 1"))
        XCTAssertEqual(HeightAdjust.wholeFeet(from: "5"), 5)
        XCTAssertNil(HeightAdjust.wholeFeet(from: "5.5"))
        XCTAssertEqual(HeightAdjust.total(feet: 5, inches: 7.5), 67.5, accuracy: 1e-9)
        XCTAssertEqual(HeightAdjust.parts(of: 67.5).feet, 5)
        XCTAssertEqual(HeightAdjust.parts(of: 67.5).inches, 7.5, accuracy: 1e-9)
        XCTAssertEqual(HeightAdjust.formatInchesPart(7.5), "7.5")
        for choice in choices {
            XCTAssertEqual(HeightAdjust.halfInches(from: HeightAdjust.formatInchesPart(choice)) ?? -1, choice, accuracy: 1e-9)
        }
    }

    func testHalfInchFieldUpdatesHeightAndFigure() throws {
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

        XCTAssertTrue(controls(UIStepper.self, in: window).isEmpty, "Height is not a stepper")
        let (feet, inches) = try heightFields(in: window)
        XCTAssertEqual(feet.text, "5", "A saved 67 in shows as 5 ft")
        XCTAssertEqual(inches.text, "7", "A saved 67 in shows as 7 in")
        XCTAssertFalse(textFields(in: window).contains { $0.text?.contains("ft") == true }, "The fields hold numbers, not the words 5 ft 7 in")

        replaceAll(in: inches, with: "7.5")
        pump()

        XCTAssertEqual(croquis.measurements.height ?? 0, 67.5, accuracy: 1e-9, "5 ft 7.5 in is 67.5 stored inches")
        XCTAssertGreaterThan(before, croquis.figure(.front).bounds.width, "The figure narrows when height grows and the circumferences stay put")

        replaceAll(in: inches, with: "7 1/2")
        pump()
        XCTAssertEqual(croquis.measurements.height ?? 0, 67.5, accuracy: 1e-9, "7 1/2 is the same half inch")
    }

    func testFreshHeightFieldsAreEmpty() throws {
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

        XCTAssertTrue(controls(UIStepper.self, in: window).isEmpty, "A new height is not a 5 ft 5 in stepper")
        XCTAssertNil(croquis.measurements.height)
        let (feet, inches) = try heightFields(in: window)
        XCTAssertEqual(feet.text ?? "", "")
        XCTAssertEqual(inches.text ?? "", "")
        XCTAssertFalse(textFields(in: window).contains { $0.text?.contains("ft") == true })
        XCTAssertFalse(textFields(in: window).contains { $0.text == "5" }, "The fresh fields are not pre-filled with 5 ft 5 in")

        replaceAll(in: feet, with: "5")
        replaceAll(in: inches, with: "7.5")
        pump()

        XCTAssertEqual(croquis.measurements.height ?? 0, 67.5, accuracy: 1e-9, "Typing 5 ft and 7.5 in stores 67.5, not the assumed 65")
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

    /// SwiftUI does not copy accessibilityIdentifier onto the underlying text field.
    /// Feet uses a number pad and is the first field; inches is the decimal field beside it.
    private func heightFields(in root: UIView) throws -> (feet: UITextField, inches: UITextField) {
        let fields = textFields(in: root)
        guard fields.count >= 2 else {
            XCTFail("Expected feet and inches fields, found \(fields.count)")
            throw HeightEditorTestError.missingField
        }
        if let feet = fields.first(where: { $0.keyboardType == .numberPad }),
           let inches = fields.drop(while: { $0 !== feet }).first(where: { $0.keyboardType == .decimalPad }) {
            return (feet, inches)
        }
        return (fields[0], fields[1])
    }

    /// Replaces the field contents the way a person typing would, so SwiftUI writes the binding.
    private func replaceAll(in field: UITextField, with text: String) {
        field.becomeFirstResponder()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        field.text = text
        field.sendActions(for: .editingChanged)
        NotificationCenter.default.post(name: UITextField.textDidChangeNotification, object: field)
    }
}

private enum HeightEditorTestError: Error { case missingField }
