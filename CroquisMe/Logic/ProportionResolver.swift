import Foundation

/// Combines typed measurements, a photo estimate, and the average figure.
/// Measurements win, the photo fills gaps, the average fills whatever is left.
struct ResolvedProportions: Equatable {
    var proportions: BodyProportions
    var sources: [ProportionKey: ProportionSource]
    /// The height the inch values were scaled with.
    var heightInches: Double
    var heightWasAssumed: Bool
}

enum ProportionResolver {
    static let assumedHeightInches = 65.0

    /// Ratio of the front width of a limb to its circumference (close to a circle).
    static let limbCircumferencePerWidth = 3.1

    static func resolve(measurements: BodyMeasurements, photo: PhotoEstimate?) -> ResolvedProportions {
        var proportions = BodyProportions.average
        var sources: [ProportionKey: ProportionSource] = [:]
        for key in ProportionKey.allCases { sources[key] = .average }

        if let photo {
            for (key, value) in photo.values where value.isFinite && value > 0 {
                proportions[key] = value
                sources[key] = .photo
            }
            // If the photo moved the shoulders and hips, shift the in-between levels with them
            // so the average bust and underbust do not end up out of order.
            for key in [ProportionKey.bustLine, .underbustLine, .highHipLine] where sources[key] == .average {
                let average = BodyProportions.average
                let a0 = average[.shoulderLine], a1 = average[.hipLine]
                let t = (average[key] - a0) / (a1 - a0)
                proportions[key] = proportions[.shoulderLine] + t * (proportions[.hipLine] - proportions[.shoulderLine])
            }
        }

        let height = measurements.height ?? assumedHeightInches
        let heightWasAssumed = measurements.height == nil
        func set(_ key: ProportionKey, _ inches: Double?, divisor: Double = 1) {
            guard let inches, inches > 0 else { return }
            proportions[key] = inches / divisor / height
            sources[key] = .measurement
        }

        set(.bustWidth, measurements.bust, divisor: PhotoEstimate.circumferencePerWidth[.bustWidth]!)
        set(.underbustWidth, measurements.underbust, divisor: PhotoEstimate.circumferencePerWidth[.underbustWidth]!)
        set(.waistWidth, measurements.waist, divisor: PhotoEstimate.circumferencePerWidth[.waistWidth]!)
        set(.highHipWidth, measurements.highHip, divisor: PhotoEstimate.circumferencePerWidth[.highHipWidth]!)
        set(.hipWidth, measurements.fullHip, divisor: PhotoEstimate.circumferencePerWidth[.hipWidth]!)
        // The back shoulder measurement runs across the curve of the back; the front silhouette is a bit wider at the deltoids.
        set(.shoulderWidth, measurements.shoulderWidth.map { $0 * 1.04 })
        set(.neckWidth, measurements.neck, divisor: limbCircumferencePerWidth)
        set(.upperArmWidth, measurements.upperArm, divisor: limbCircumferencePerWidth)
        set(.thighWidth, measurements.thigh, divisor: limbCircumferencePerWidth)
        set(.calfWidth, measurements.calf, divisor: limbCircumferencePerWidth)
        set(.armLength, measurements.armLength)

        if let inseam = measurements.inseam, inseam > 0, inseam < height {
            proportions[.crotch] = (height - inseam) / height
            sources[.crotch] = .measurement
        }
        if let napeToWaist = measurements.napeToWaist, napeToWaist > 0 {
            proportions[.waistLine] = proportions[.neckBase] + napeToWaist / height
            sources[.waistLine] = .measurement
        }
        // High hip is measured about 4 in below the waist when typed in.
        if measurements.highHip != nil, sources[.highHipLine] != .photo {
            proportions[.highHipLine] = proportions[.waistLine] + 4 / height
        }

        // When the photo gave no thigh width but the hip is known, keep the thigh in step with the hip.
        if sources[.thighWidth] == .average, sources[.hipWidth] != .average {
            let ratio = BodyProportions.average[.thighWidth] / BodyProportions.average[.hipWidth]
            proportions[.thighWidth] = proportions[.hipWidth] * ratio
        }

        proportions.enforceSanity()
        return ResolvedProportions(proportions: proportions, sources: sources, heightInches: height, heightWasAssumed: heightWasAssumed)
    }
}
