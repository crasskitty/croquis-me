import Foundation

/// Body measurements in inches. Every field is optional: the photo or the average figure fills gaps.
struct BodyMeasurements: Codable, Equatable {
    var height: Double?
    var bust: Double?
    var underbust: Double?
    var waist: Double?
    var highHip: Double?
    var fullHip: Double?
    var shoulderWidth: Double?
    var inseam: Double?

    // Optional extras.
    var neck: Double?
    var napeToWaist: Double?
    var armLength: Double?
    var upperArm: Double?
    var thigh: Double?
    var calf: Double?

    enum Field: String, CaseIterable, Identifiable {
        case height, bust, underbust, waist, highHip, fullHip, shoulderWidth, inseam
        case neck, napeToWaist, armLength, upperArm, thigh, calf

        var id: String { rawValue }

        var label: String {
            switch self {
            case .height: return "Height"
            case .bust: return "Bust"
            case .underbust: return "Underbust"
            case .waist: return "Waist"
            case .highHip: return "High hip"
            case .fullHip: return "Full hip"
            case .shoulderWidth: return "Shoulder width"
            case .inseam: return "Inseam"
            case .neck: return "Neck"
            case .napeToWaist: return "Nape to waist"
            case .armLength: return "Arm length"
            case .upperArm: return "Upper arm"
            case .thigh: return "Thigh"
            case .calf: return "Calf"
            }
        }

        var help: String {
            switch self {
            case .height: return "Barefoot, standing straight, floor to top of head."
            case .bust: return "Around the fullest part of the bust, tape level."
            case .underbust: return "Snug around the ribcage just under the bust."
            case .waist: return "Around the natural waist, the narrowest point."
            case .highHip: return "Around the hip bones, about 4 in (10 cm) below the waist."
            case .fullHip: return "Around the fullest part of the seat."
            case .shoulderWidth: return "Across the back from shoulder point to shoulder point."
            case .inseam: return "Crotch to floor along the inside of the leg."
            case .neck: return "Around the base of the neck."
            case .napeToWaist: return "Back neck bone down to the natural waist."
            case .armLength: return "Shoulder point to wrist bone, arm relaxed."
            case .upperArm: return "Around the fullest part of the upper arm."
            case .thigh: return "Around the fullest part of one thigh."
            case .calf: return "Around the fullest part of one calf."
            }
        }

        var isCore: Bool {
            switch self {
            case .height, .bust, .underbust, .waist, .highHip, .fullHip, .shoulderWidth, .inseam: return true
            default: return false
            }
        }

        /// A sane range in inches, used to reject typos like 340 for a bust.
        var plausibleInches: ClosedRange<Double> {
            switch self {
            case .height: return 36...90
            case .bust, .underbust, .waist, .highHip, .fullHip: return 15...90
            case .shoulderWidth: return 8...30
            case .inseam: return 15...45
            case .neck: return 8...30
            case .napeToWaist: return 8...30
            case .armLength: return 12...40
            case .upperArm, .thigh, .calf: return 5...45
            }
        }
    }

    subscript(field: Field) -> Double? {
        get {
            switch field {
            case .height: return height
            case .bust: return bust
            case .underbust: return underbust
            case .waist: return waist
            case .highHip: return highHip
            case .fullHip: return fullHip
            case .shoulderWidth: return shoulderWidth
            case .inseam: return inseam
            case .neck: return neck
            case .napeToWaist: return napeToWaist
            case .armLength: return armLength
            case .upperArm: return upperArm
            case .thigh: return thigh
            case .calf: return calf
            }
        }
        set {
            switch field {
            case .height: height = newValue
            case .bust: bust = newValue
            case .underbust: underbust = newValue
            case .waist: waist = newValue
            case .highHip: highHip = newValue
            case .fullHip: fullHip = newValue
            case .shoulderWidth: shoulderWidth = newValue
            case .inseam: inseam = newValue
            case .neck: neck = newValue
            case .napeToWaist: napeToWaist = newValue
            case .armLength: armLength = newValue
            case .upperArm: upperArm = newValue
            case .thigh: thigh = newValue
            case .calf: calf = newValue
            }
        }
    }

    var isEmpty: Bool { Field.allCases.allSatisfy { self[$0] == nil } }

    var filledCount: Int { Field.allCases.filter { self[$0] != nil }.count }
}
