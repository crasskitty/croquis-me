import Foundation

/// A point in a photo, normalized: x is 0...1 across the width, y is 0...1 down from the top.
struct NormalizedPoint: Codable, Equatable {
    var x: Double
    var y: Double
}

/// One row of the person segmentation mask: where the body run that contains the
/// body's center starts and ends. Arms held slightly away from the body show up as
/// separate runs and are left out.
struct MaskRow: Codable, Equatable {
    var y: Double
    var left: Double
    var right: Double

    var width: Double { right - left }
}

/// Joints Vision found, named in the subject's own left and right.
enum BodyJoint: String, Codable, CaseIterable {
    case nose, leftEye, rightEye, leftEar, rightEar, neck
    case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
    case root, leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle
}

/// What the app keeps from a photo. The photo itself is stored separately and never leaves the device
/// unless the person turns on AI rendering and chooses to send it.
struct PhotoLandmarks: Codable, Equatable {
    var imageWidth: Double
    var imageHeight: Double
    var joints: [String: NormalizedPoint]
    var maskRows: [MaskRow]
    /// Top of the head and bottom of the feet from the mask, when a mask was available.
    var maskTop: Double?
    var maskBottom: Double?

    func joint(_ joint: BodyJoint) -> NormalizedPoint? { joints[joint.rawValue] }

    var aspect: Double { imageHeight > 0 ? imageWidth / imageHeight : 1 }

    /// Which core joints are missing, for a friendly hint on screen.
    var missingCoreJoints: [BodyJoint] {
        let core: [BodyJoint] = [.nose, .neck, .leftShoulder, .rightShoulder, .leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle]
        return core.filter { joints[$0.rawValue] == nil }
    }
}

/// Proportions read from a front, full-body photo. Every value is a fraction of the person's height.
struct PhotoEstimate: Equatable {
    var values: [ProportionKey: Double]
    var notes: [String]

    /// Ratios between the front width of a body section and its circumference,
    /// treating each section as an ellipse that is shallower front to back than side to side.
    static let circumferencePerWidth: [ProportionKey: Double] = [
        .bustWidth: 2.78,
        .underbustWidth: 2.80,
        .waistWidth: 2.75,
        .highHipWidth: 2.72,
        .hipWidth: 2.70
    ]

    init(values: [ProportionKey: Double], notes: [String]) {
        self.values = values
        self.notes = notes
    }

    init?(landmarks: PhotoLandmarks) {
        var notes: [String] = []
        func y(_ joint: BodyJoint) -> Double? { landmarks.joint(joint).map { $0.y * landmarks.imageHeight } }
        func x(_ joint: BodyJoint) -> Double? { landmarks.joint(joint).map { $0.x * landmarks.imageWidth } }
        func mid(_ a: Double?, _ b: Double?) -> Double? {
            switch (a, b) {
            case let (a?, b?): return (a + b) / 2
            case let (a?, nil): return a
            case let (nil, b?): return b
            default: return nil
            }
        }

        guard let shoulderY = mid(y(.leftShoulder), y(.rightShoulder)),
              let hipJointY = mid(y(.leftHip), y(.rightHip)),
              let ankleY = mid(y(.leftAnkle), y(.rightAnkle)) else {
            return nil
        }
        let neckY = y(.neck) ?? shoulderY
        let noseY = y(.nose) ?? (neckY - (hipJointY - shoulderY) * 0.32)

        var top = noseY - (neckY - noseY) * 1.15
        if let maskTop = landmarks.maskTop { top = maskTop * landmarks.imageHeight } else { notes.append("No body outline found, so the top of the head is estimated from the face.") }
        var bottom = ankleY + (ankleY - top) * 0.045
        if let maskBottom = landmarks.maskBottom { bottom = maskBottom * landmarks.imageHeight }
        let height = bottom - top
        guard height > 50 else { return nil }

        func frac(_ value: Double) -> Double { (value - top) / height }

        var values: [ProportionKey: Double] = [:]
        values[.shoulderLine] = frac(shoulderY)
        // Vision's neck point sits between the shoulders, a little below the neck base.
        values[.neckBase] = frac(neckY) - 0.012
        // Chin: about 70% of the way from the nose to the neck point.
        values[.chin] = frac(noseY + (neckY - noseY) * 0.62)
        // Vision's hip joints sit near the full-hip level.
        values[.hipLine] = frac(hipJointY) + 0.01
        if let kneeY = mid(y(.leftKnee), y(.rightKnee)) { values[.knee] = frac(kneeY) }
        values[.ankle] = frac(ankleY)

        if let left = x(.leftShoulder), let right = x(.rightShoulder) {
            // Joints sit inside the shoulder edge; the outer deltoid adds about 18%.
            values[.shoulderWidth] = abs(left - right) * 1.18 / height
        }
        if let wrist = landmarks.joint(.leftWrist) ?? landmarks.joint(.rightWrist),
           let shoulder = landmarks.joint(.leftShoulder) ?? landmarks.joint(.rightShoulder) {
            let dx = (wrist.x - shoulder.x) * landmarks.imageWidth
            let dy = (wrist.y - shoulder.y) * landmarks.imageHeight
            values[.armLength] = (dx * dx + dy * dy).squareRoot() / height
        }

        // Widths from the outline, only between shoulders and crotch.
        let rows = landmarks.maskRows.map { row -> (level: Double, width: Double) in
            (frac(row.y * landmarks.imageHeight), row.width * landmarks.imageWidth / height)
        }
        if rows.count >= 8 {
            let shoulder = values[.shoulderLine] ?? 0.19
            let hip = values[.hipLine] ?? 0.5
            let torso = hip - shoulder
            func widthNear(_ level: Double) -> Double? {
                rows.min(by: { abs($0.level - level) < abs($1.level - level) }).flatMap { abs($0.level - level) < 0.02 ? $0.width : nil }
            }
            // Waist: narrowest torso row between 45% and 80% of the way from shoulder to hip.
            let waistBand = rows.filter { $0.level > shoulder + torso * 0.45 && $0.level < shoulder + torso * 0.80 }
            if let waist = waistBand.min(by: { $0.width < $1.width }) {
                values[.waistLine] = waist.level
                values[.waistWidth] = waist.width
            }
            // Full hip: widest row between the waist and a little below the hip joints.
            let waistLevel = values[.waistLine] ?? (shoulder + torso * 0.65)
            let hipBand = rows.filter { $0.level > waistLevel + 0.03 && $0.level < hip + 0.05 }
            if let widest = hipBand.max(by: { $0.width < $1.width }) {
                values[.hipLine] = widest.level
                values[.hipWidth] = widest.width
            }
            let bustLevel = shoulder + torso * 0.30
            if let bust = widthNear(bustLevel) {
                values[.bustLine] = bustLevel
                values[.bustWidth] = bust
            }
            let highHipLevel = waistLevel + ((values[.hipLine] ?? hip) - waistLevel) * 0.5
            if let highHip = widthNear(highHipLevel) {
                values[.highHipLine] = highHipLevel
                values[.highHipWidth] = highHip
            }
            // Below the crotch the center of the image falls between the legs, so the center run
            // either disappears (a gap in the rows) or narrows sharply where the thighs touch.
            let hipLevel = values[.hipLine] ?? hip
            let hipWidth = values[.hipWidth] ?? 1
            let below = rows.filter { $0.level > hipLevel }.sorted { $0.level < $1.level }
            var previous = rows.filter { $0.level <= hipLevel }.max(by: { $0.level < $1.level })
            for row in below where row.level < hipLevel + 0.12 {
                if let last = previous, row.level - last.level > 0.012 || row.width < hipWidth * 0.6 {
                    values[.crotch] = last.level
                    break
                }
                previous = row
            }
            // The center run can also simply stop below the hips (legs apart, nothing more on the
            // center line). If the outline goes on well below that, the stop is the crotch.
            if values[.crotch] == nil, let last = previous, last.level > hipLevel - 0.02,
               last.level < hipLevel + 0.12, last.level < 0.85,
               !rows.contains(where: { $0.level > last.level }) {
                values[.crotch] = last.level
            }
        } else {
            notes.append("Hold your arms a little away from your body so the outline can measure your waist and hips.")
        }

        self.values = values
        self.notes = notes
    }

    /// Circumference estimates in inches, for showing next to the typed fields.
    func estimatedMeasurements(heightInches: Double) -> BodyMeasurements {
        var m = BodyMeasurements()
        func circ(_ key: ProportionKey) -> Double? {
            guard let width = values[key], let factor = Self.circumferencePerWidth[key] else { return nil }
            return width * heightInches * factor
        }
        m.bust = circ(.bustWidth)
        m.waist = circ(.waistWidth)
        m.highHip = circ(.highHipWidth)
        m.fullHip = circ(.hipWidth)
        m.shoulderWidth = values[.shoulderWidth].map { $0 * heightInches * 0.96 }
        m.inseam = values[.crotch].map { (1 - $0) * heightInches }
        m.armLength = values[.armLength].map { $0 * heightInches }
        return m
    }
}
