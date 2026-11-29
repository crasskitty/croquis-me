import Foundation

/// Every number the figure is built from, as a fraction of total height (top of head = 0, floor = 1).
/// Widths are front-view widths, also as a fraction of height.
enum ProportionKey: String, CaseIterable, Codable, Identifiable {
    // Vertical levels, top to bottom.
    case chin, neckBase, shoulderLine, bustLine, underbustLine, waistLine, highHipLine, hipLine, crotch, knee, ankle
    // Front widths.
    case headWidth, neckWidth, shoulderWidth, bustWidth, underbustWidth, waistWidth, highHipWidth, hipWidth
    case thighWidth, kneeWidth, calfWidth, ankleWidth, upperArmWidth, wristWidth
    // Lengths.
    case armLength

    var id: String { rawValue }

    static let levels: [ProportionKey] = [.chin, .neckBase, .shoulderLine, .bustLine, .underbustLine, .waistLine, .highHipLine, .hipLine, .crotch, .knee, .ankle]

    var isLevel: Bool { Self.levels.contains(self) }

    var label: String {
        switch self {
        case .chin: return "Chin"
        case .neckBase: return "Neck base"
        case .shoulderLine: return "Shoulder line"
        case .bustLine: return "Bust line"
        case .underbustLine: return "Underbust line"
        case .waistLine: return "Waist line"
        case .highHipLine: return "High hip line"
        case .hipLine: return "Full hip line"
        case .crotch: return "Crotch"
        case .knee: return "Knee"
        case .ankle: return "Ankle"
        case .headWidth: return "Head width"
        case .neckWidth: return "Neck width"
        case .shoulderWidth: return "Shoulder width"
        case .bustWidth: return "Bust width"
        case .underbustWidth: return "Underbust width"
        case .waistWidth: return "Waist width"
        case .highHipWidth: return "High hip width"
        case .hipWidth: return "Full hip width"
        case .thighWidth: return "Thigh width"
        case .kneeWidth: return "Knee width"
        case .calfWidth: return "Calf width"
        case .ankleWidth: return "Ankle width"
        case .upperArmWidth: return "Upper arm width"
        case .wristWidth: return "Wrist width"
        case .armLength: return "Arm length"
        }
    }
}

enum ProportionSource: String, Codable {
    case measurement
    case photo
    case average

    var label: String {
        switch self {
        case .measurement: return "Your measurement"
        case .photo: return "From your photo"
        case .average: return "Average figure"
        }
    }
}

struct BodyProportions: Codable, Equatable {
    var values: [ProportionKey: Double]

    subscript(key: ProportionKey) -> Double {
        get { values[key] ?? Self.average.values[key] ?? 0 }
        set { values[key] = newValue }
    }

    /// Head height as a fraction of the whole figure.
    var headFraction: Double { self[.chin] }

    /// Heads tall, e.g. 7.3 for a typical adult.
    var headsTall: Double { headFraction > 0 ? 1 / headFraction : 0 }

    /// An average adult woman about 65 in (165 cm) tall, roughly 7.3 heads.
    static let average = BodyProportions(values: [
        .chin: 0.137,
        .neckBase: 0.170,
        .shoulderLine: 0.186,
        .bustLine: 0.280,
        .underbustLine: 0.318,
        .waistLine: 0.385,
        .highHipLine: 0.445,
        .hipLine: 0.500,
        .crotch: 0.535,
        .knee: 0.720,
        .ankle: 0.955,
        .headWidth: 0.090,
        .neckWidth: 0.066,
        .shoulderWidth: 0.238,
        .bustWidth: 0.177,
        .underbustWidth: 0.152,
        .waistWidth: 0.150,
        .highHipWidth: 0.185,
        .hipWidth: 0.208,
        .thighWidth: 0.097,
        .kneeWidth: 0.064,
        .calfWidth: 0.060,
        .ankleWidth: 0.038,
        .upperArmWidth: 0.054,
        .wristWidth: 0.033,
        .armLength: 0.355
    ])

    /// Keeps the levels in top-to-bottom order and every width drawable.
    /// Keys in `preserving` are real measurements. They stay at the measured
    /// value. Only a second measurement that would cross them is eased apart
    /// by the minimum gap. Neighbors that came from the average move instead,
    /// so a guard cannot pull a typed bust, waist, hip, or inseam back to the average.
    /// Widths that are not measurements stay inside 1% to 60% of height.
    /// A measured width may run from 0.4% to 95% of height, which still draws
    /// and covers a plausible tape on a short or tall body.
    mutating func enforceSanity(preserving locked: Set<ProportionKey> = []) {
        let gap = 0.008
        for key in ProportionKey.allCases where !key.isLevel {
            let value = self[key]
            if locked.contains(key) {
                self[key] = value.isFinite ? min(max(value, 0.004), 0.95) : 0.01
            } else {
                self[key] = min(max(value.isFinite ? value : 0.01, 0.01), 0.6)
            }
        }

        let keys = ProportionKey.levels
        let lockedLevels = keys.filter { locked.contains($0) }
        guard !lockedLevels.isEmpty else {
            var previous = 0.0
            for key in keys {
                let clamped = min(max(self[key], previous + gap), 0.99)
                self[key] = clamped
                previous = clamped
            }
            return
        }

        var y = keys.map { self[$0] }
        for index in y.indices where locked.contains(keys[index]) {
            y[index] = min(max(y[index], 0.02), 0.97)
        }
        // Two tapes that land on top of each other are separated by `gap` only.
        var previousLocked: Int?
        for index in y.indices where locked.contains(keys[index]) {
            if let previous = previousLocked, y[index] < y[previous] + gap {
                y[index] = y[previous] + gap
                if y[index] > 0.97 {
                    y[index] = 0.97
                    y[previous] = y[index] - gap
                }
            }
            previousLocked = index
        }
        for _ in 0..<4 {
            var previous = 0.0
            for index in y.indices {
                if locked.contains(keys[index]) {
                    previous = y[index]
                    continue
                }
                if y[index] < previous + gap { y[index] = previous + gap }
                previous = y[index]
            }
            var next = 1.0
            for index in y.indices.reversed() {
                if locked.contains(keys[index]) {
                    next = y[index]
                    continue
                }
                if y[index] > next - gap { y[index] = next - gap }
                next = y[index]
            }
        }
        var previous = 0.0
        for index in y.indices {
            if locked.contains(keys[index]) {
                previous = y[index]
                continue
            }
            y[index] = min(max(y[index], previous + gap), 0.99)
            previous = y[index]
        }
        for index in y.indices { self[keys[index]] = y[index] }
    }
}

extension BodyProportions {
    // Codable support for a dictionary keyed by an enum: store as [String: Double].
    enum CodingKeys: String, CodingKey { case values }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decode([String: Double].self, forKey: .values)
        var values: [ProportionKey: Double] = [:]
        for (key, value) in raw {
            if let typed = ProportionKey(rawValue: key) { values[typed] = value }
        }
        self.values = values
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        var raw: [String: Double] = [:]
        for (key, value) in values { raw[key.rawValue] = value }
        try container.encode(raw, forKey: .values)
    }
}
