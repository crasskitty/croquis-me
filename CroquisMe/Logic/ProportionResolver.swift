import Foundation

/// Builds the figure from typed measurements. An empty field stays on the average figure.
/// A photo estimate is not used: there is no photo, and a filled tape is never replaced by one.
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
        // `photo` remains in the signature so older call sites compile. It does not change the figure.
        _ = photo
        var proportions = BodyProportions.average
        var sources: [ProportionKey: ProportionSource] = [:]
        for key in ProportionKey.allCases { sources[key] = .average }

        let typedHeight = measurements.height.flatMap { $0 > 0 ? $0 : nil }
        let height = typedHeight ?? assumedHeightInches
        let heightWasAssumed = typedHeight == nil
        func set(_ key: ProportionKey, _ inches: Double?, divisor: Double = 1) {
            guard let inches, inches > 0, inches.isFinite else { return }
            proportions[key] = inches / divisor / height
            sources[key] = .measurement
        }

        set(.bustWidth, measurements.bust, divisor: PhotoEstimate.circumferencePerWidth[.bustWidth]!)
        set(.underbustWidth, measurements.underbust, divisor: PhotoEstimate.circumferencePerWidth[.underbustWidth]!)
        set(.waistWidth, measurements.waist, divisor: PhotoEstimate.circumferencePerWidth[.waistWidth]!)
        set(.highHipWidth, measurements.highHip, divisor: PhotoEstimate.circumferencePerWidth[.highHipWidth]!)
        set(.hipWidth, measurements.fullHip, divisor: PhotoEstimate.circumferencePerWidth[.hipWidth]!)
        // Across-the-back shoulder tape. The front silhouette includes the deltoid, about 4% wider.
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
        if let napeToWaist = measurements.napeToWaist, napeToWaist > 0, napeToWaist < height {
            proportions[.waistLine] = proportions[.neckBase] + napeToWaist / height
            sources[.waistLine] = .measurement
        }
        // High hip sits about 4 in below the waist. Move that line when either tape is filled,
        // so an average high-hip level cannot sit above a measured waist.
        if measurements.highHip != nil || measurements.napeToWaist != nil {
            proportions[.highHipLine] = proportions[.waistLine] + 4 / height
            sources[.highHipLine] = .measurement
        }

        // A missing thigh follows the hip. A typed thigh is left alone.
        if sources[.thighWidth] == .average, sources[.hipWidth] != .average {
            let ratio = BodyProportions.average[.thighWidth] / BodyProportions.average[.hipWidth]
            proportions[.thighWidth] = proportions[.hipWidth] * ratio
        }

        let locked = Set(sources.filter { $0.value == .measurement }.map(\.key))
        proportions.enforceSanity(preserving: locked)
        return ResolvedProportions(proportions: proportions, sources: sources, heightInches: height, heightWasAssumed: heightWasAssumed)
    }
}
