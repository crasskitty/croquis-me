import Foundation

/// Lengths are stored in inches everywhere. The screen converts when the unit is centimeters.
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

    func format(inches: Double) -> String {
        let value = fromInches(inches)
        let digits = self == .inches ? 2 : 1
        var text = String(format: "%.\(digits)f", value)
        while text.contains(".") && (text.hasSuffix("0") || text.hasSuffix(".")) {
            text.removeLast()
        }
        return "\(text) \(shortLabel)"
    }

    /// Parses typed text such as "34", "34.5", "34,5" or "34 1/2" (inches only).
    func parse(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !trimmed.isEmpty else { return nil }
        if let plain = Double(trimmed) { return plain > 0 ? toInches(plain) : nil }
        let parts = trimmed.split(separator: " ")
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
        return total > 0 ? toInches(total) : nil
    }
}
