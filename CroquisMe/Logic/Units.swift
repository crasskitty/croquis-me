import Foundation

/// Lengths are stored in inches everywhere. The screen converts when the unit is centimeters.
/// Height in inches is feet and inches; every other measurement is one number.
enum LengthUnit: String, CaseIterable, Codable, Identifiable {
    case inches
    case centimeters

    var id: String { rawValue }

    static let centimetersPerInch = 2.54

    var shortLabel: String {
        switch self {
        case .inches: return "in"
        case .centimeters: return "cm"
        }
    }

    var displayName: String {
        switch self {
        case .inches: return "Inches"
        case .centimeters: return "Centimeters"
        }
    }

    /// Converts a stored inch value into this unit for display.
    func fromInches(_ inches: Double) -> Double {
        switch self {
        case .inches: return inches
        case .centimeters: return inches * Self.centimetersPerInch
        }
    }

    /// Converts a value the person typed in this unit back to inches for storage.
    func toInches(_ value: Double) -> Double {
        switch self {
        case .inches: return value
        case .centimeters: return value / Self.centimetersPerInch
        }
    }

    /// The number only, without a unit label.
    func number(fromInches inches: Double) -> String {
        Self.trimmedDecimal(fromInches(inches), digits: self == .inches ? 2 : 1)
    }

    func format(inches: Double) -> String {
        "\(number(fromInches: inches)) \(shortLabel)"
    }

    /// Height for display. Inches mode is feet and inches (`5 ft 7 in`). Centimeters stay one number (`170.2 cm`).
    func formatHeight(inches: Double) -> String {
        switch self {
        case .inches: return Self.feetAndInches(fromInches: inches)
        case .centimeters: return format(inches: inches)
        }
    }

    /// "5 ft 5 in (165 cm)" for the missing-height sentence. Centimeters are rounded to a whole number.
    static func heightNote(inches: Double) -> String {
        let cm = Int((inches * centimetersPerInch).rounded())
        return "\(LengthUnit.inches.formatHeight(inches: inches)) (\(cm) cm)"
    }

    /// Parses typed text such as "34", "34.5", "34,5" or "34 1/2" into stored inches.
    func parse(_ text: String) -> Double? {
        guard let value = Self.parsePlainNumber(text), value > 0 else { return nil }
        return toInches(value)
    }

    /// Parses a height into stored inches.
    /// Inches mode accepts feet and inches (`5 ft 7 in`, `5'7"`) and a plain inch count (`67`, `67 1/2`).
    /// Centimeters mode accepts a centimeter count only.
    func parseHeight(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if self == .inches, let feet = Self.parseFeetAndInches(trimmed) { return feet }
        return parse(trimmed)
    }

    /// `67` inches is `5 ft 7 in`. A zero remainder stays, so 72 inches is `6 ft 0 in`.
    static func feetAndInches(fromInches total: Double) -> String {
        let safe = max(0, total)
        var feet = Int(floor(safe / 12))
        var inches = ((safe - Double(feet) * 12) * 100).rounded() / 100
        if inches >= 12 {
            feet += 1
            inches = 0
        }
        return "\(feet) ft \(trimmedDecimal(inches, digits: 2)) in"
    }

    /// Accepts `5 ft 7 in`, `5 ft 7`, `5'7"`, `5' 7"`, and `5 ft 7 1/2 in`. Returns nil when there is no feet marker.
    static func parseFeetAndInches(_ raw: String) -> Double? {
        let text = normalizedFeetText(raw)
        let parts: (feet: Substring, inches: Substring)
        if let range = text.range(of: "ft") {
            parts = (text[..<range.lowerBound], text[range.upperBound...])
        } else if let range = text.range(of: "'") {
            parts = (text[..<range.lowerBound], text[range.upperBound...])
        } else {
            return nil
        }
        let feetText = parts.feet.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let feet = Double(feetText), feet >= 0 else { return nil }
        var inchesText = parts.inches.trimmingCharacters(in: .whitespaces)
        if inchesText.hasSuffix("\"") { inchesText.removeLast() }
        inchesText = inchesText.replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespaces)
        if inchesText.hasSuffix("in") {
            inchesText.removeLast(2)
            inchesText = inchesText.trimmingCharacters(in: .whitespaces)
        }
        let inches: Double
        if inchesText.isEmpty {
            inches = 0
        } else if let value = parsePlainNumber(inchesText), value >= 0 {
            inches = value
        } else {
            return nil
        }
        let total = feet * 12 + inches
        return total > 0 ? total : nil
    }

    /// A number such as "34", "34.5", "34,5", "34 1/2", or "0".
    static func parsePlainNumber(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !trimmed.isEmpty else { return nil }
        if let plain = Double(trimmed) { return plain >= 0 ? plain : nil }
        let parts = trimmed.split(separator: " ")
        guard !parts.isEmpty else { return nil }
        var total = 0.0
        for part in parts {
            if part.contains("/") {
                let fraction = part.split(separator: "/")
                guard fraction.count == 2, let top = Double(fraction[0]), let bottom = Double(fraction[1]), bottom != 0 else {
                    return nil
                }
                total += top / bottom
            } else if let whole = Double(part) {
                total += whole
            } else {
                return nil
            }
        }
        return total >= 0 ? total : nil
    }

    private static func normalizedFeetText(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let swaps = [
            ("′", "'"), ("’", "'"), ("‛", "'"), ("´", "'"),
            ("″", "\""), ("“", "\""), ("”", "\""),
            ("feet", "ft"), ("foot", "ft"),
            ("inches", "in"), ("inch", "in"),
        ]
        for (from, to) in swaps {
            text = text.replacingOccurrences(of: from, with: to)
        }
        return text
    }

    /// A field number such as `7.5` or `7`, with trailing zeros removed.
    static func plainNumber(_ value: Double) -> String {
        trimmedDecimal(value, digits: 2)
    }

    private static func trimmedDecimal(_ value: Double, digits: Int) -> String {
        var text = String(format: "%.\(digits)f", value)
        while text.contains(".") && (text.hasSuffix("0") || text.hasSuffix(".")) {
            text.removeLast()
        }
        return text
    }
}

/// Feet and inches for the height fields. Stored height stays in inches, inside the plausible range.
enum HeightAdjust {
    static var bounds: ClosedRange<Double> { BodyMeasurements.Field.height.plausibleInches }

    /// Half inches the inches field accepts: 0, 0.5, 1, … 11.5.
    static let inchStep = 0.5
    static let maximumInchesPart = 11.5

    /// 3...7 ft covers 36...90 inches. A 7 ft person can only have a few inches left.
    static var feetRange: ClosedRange<Int> {
        Int(bounds.lowerBound / 12)...Int(bounds.upperBound / 12)
    }

    static var inchChoices: [Double] {
        var values: [Double] = []
        var value = 0.0
        while value <= maximumInchesPart + 1e-9 {
            values.append((value / inchStep).rounded() * inchStep)
            value += inchStep
        }
        return values
    }

    static func normalized(_ total: Double) -> Double {
        let clamped = min(max(total, bounds.lowerBound), bounds.upperBound)
        return (clamped * 100).rounded() / 100
    }

    static func parts(of total: Double) -> (feet: Int, inches: Double) {
        let clamped = normalized(total)
        var feet = Int(floor(clamped / 12))
        var inches = ((clamped - Double(feet) * 12) * 100).rounded() / 100
        if inches >= 12 {
            feet += 1
            inches -= 12
        }
        return (feet, inches)
    }

    static func total(feet: Int, inches: Double) -> Double {
        normalized(Double(feet) * 12 + inches)
    }

    /// Inch span that stays inside `bounds` for this many feet. Always contains `current`.
    /// The top of the span is a half inch (`11.5`) unless the plausible range stops sooner.
    static func inchesRange(feet: Int, current: Double) -> ClosedRange<Double> {
        let room = bounds.upperBound - Double(feet) * 12
        let floor = max(0, bounds.lowerBound - Double(feet) * 12)
        let cap = min(maximumInchesPart, max(0, room))
        let lower = min(floor, current)
        let upper = max(cap, current)
        return min(lower, upper)...max(lower, upper)
    }

    /// Whole feet typed in the feet field. `5` is feet. `5.5` is not.
    static func wholeFeet(from text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let feet = Int(trimmed), feet >= 0 else { return nil }
        return feet
    }

    /// Inches typed in the inches field. Accepts `7.5` and `7 1/2`. Rejects anything off the half-inch steps, and rejects 12 and above.
    static func halfInches(from text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasSuffix(".") || trimmed.hasSuffix(",") || trimmed.hasSuffix("/") { return nil }
        // "7 1" is the start of "7 1/2", not eight inches.
        if trimmed.contains(" "), !trimmed.contains("/") { return nil }
        guard let value = LengthUnit.parsePlainNumber(trimmed) else { return nil }
        let snapped = (value / inchStep).rounded() * inchStep
        guard abs(value - snapped) < 0.001 else { return nil }
        guard snapped >= -0.001, snapped <= maximumInchesPart + 0.001 else { return nil }
        return min(maximumInchesPart, max(0, snapped))
    }

    static func formatInchesPart(_ inches: Double) -> String {
        LengthUnit.plainNumber(inches)
    }
}
