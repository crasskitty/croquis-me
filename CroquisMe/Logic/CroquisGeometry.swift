import CoreGraphics
import Foundation

enum FigureMode: String, Codable, CaseIterable, Identifiable {
    case fashion
    case trueToBody

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fashion: return "Fashion (9 heads)"
        case .trueToBody: return "True to body"
        }
    }
}

enum FigureView: String, Codable, CaseIterable, Identifiable {
    case front
    case back

    var id: String { rawValue }
    var label: String { self == .front ? "Front" : "Back" }
}

enum FigurePose: String, Codable, CaseIterable, Identifiable {
    case standing
    case walking

    var id: String { rawValue }

    var label: String {
        switch self {
        case .standing: return "Standing"
        case .walking: return "Hip-shift walk"
        }
    }
}

/// OpenPose / COCO-18 keypoint order, named in the subject's own left and right.
enum PoseKeypoint: Int, CaseIterable {
    case nose = 0, neck, rightShoulder, rightElbow, rightWrist, leftShoulder, leftElbow, leftWrist
    case rightHip, rightKnee, rightAnkle, leftHip, leftKnee, leftAnkle, rightEye, leftEye, rightEar, leftEar
}

enum GuideKind: String {
    case centerLine, levelLine, princessLine, apex, faceGuide, backDetail
}

struct GuideStroke {
    var kind: GuideKind
    var path: CGPath
}

/// A finished figure in figure units: the top of the head is y = 0, the floor is y = `height`, the center is x = 0.
struct CroquisFigure {
    var view: FigureView
    var height: CGFloat
    var body: CGPath
    var arms: [CGPath]
    var guides: [GuideStroke]
    var keypoints: [PoseKeypoint: CGPoint]
    var levels: [ProportionKey: CGFloat]

    var bounds: CGRect {
        var rect = body.boundingBoxOfPath
        for arm in arms { rect = rect.union(arm.boundingBoxOfPath) }
        return rect
    }
}

enum CroquisGeometry {
    static let unitHeight: CGFloat = 1000

    /// Turns body proportions into the proportions the figure is drawn with.
    /// Fashion mode keeps the torso true to the body (bust, waist and hip relationships stay yours)
    /// while shrinking the head to 1/9 of the figure and lengthening the legs.
    static func figureProportions(_ body: BodyProportions, mode: FigureMode) -> BodyProportions {
        guard mode == .fashion else { return body }
        let headTarget = 1.0 / 9.0
        let crotchTarget = 4.3 / 9.0
        let ankleTarget = 8.55 / 9.0
        let chin = body[.chin], crotch = body[.crotch], ankle = body[.ankle]
        func mapLevel(_ level: Double) -> Double {
            if level <= chin { return level / chin * headTarget }
            if level <= crotch { return headTarget + (level - chin) / (crotch - chin) * (crotchTarget - headTarget) }
            if level <= ankle { return crotchTarget + (level - crotch) / (ankle - crotch) * (ankleTarget - crotchTarget) }
            return ankleTarget + (level - ankle) / (1 - ankle) * (1 - ankleTarget)
        }
        let torsoScale = (crotchTarget - headTarget) / (crotch - chin)
        var result = body
        for key in ProportionKey.allCases {
            if key.isLevel {
                result[key] = mapLevel(body[key])
            } else if key == .headWidth {
                result[key] = body[key] * headTarget / chin
            } else if key == .armLength {
                result[key] = body[key] * torsoScale * 1.12
            } else {
                result[key] = body[key] * torsoScale
            }
        }
        return result
    }

    static func make(proportions body: BodyProportions, mode: FigureMode, pose: FigurePose, view: FigureView) -> CroquisFigure {
        let p = figureProportions(body, mode: mode)
        let H = unitHeight
        func L(_ key: ProportionKey) -> CGFloat { CGFloat(p[key]) * H }

        let walking = pose == .walking
        // Subject's right side is drawn at negative x in the front view.
        let shoulderTilt: CGFloat = walking ? -4 * .pi / 180 : 0
        let hipTilt: CGFloat = walking ? 7 * .pi / 180 : 0
        let hipShift: CGFloat = walking ? -0.028 * H : 0

        // Torso slices rotate and shift so the pelvis tilts one way and the shoulders the other.
        func angle(at y: CGFloat) -> CGFloat {
            let shoulder = L(.shoulderLine), waist = L(.waistLine), hip = L(.hipLine)
            if y <= shoulder { return shoulderTilt }
            if y <= waist { return lerp(shoulderTilt, 0, (y - shoulder) / max(waist - shoulder, 1)) }
            if y <= hip { return lerp(0, hipTilt, (y - waist) / max(hip - waist, 1)) }
            return hipTilt
        }
        func shift(at y: CGFloat) -> CGFloat {
            let bust = L(.bustLine), hip = L(.hipLine)
            if y <= bust { return 0 }
            if y <= hip { return hipShift * smooth((y - bust) / max(hip - bust, 1)) }
            return hipShift
        }
        func deform(_ point: CGPoint) -> CGPoint {
            let a = angle(at: point.y)
            let center = CGPoint(x: shift(at: point.y), y: point.y)
            return CGPoint(x: center.x + point.x * cos(a), y: center.y + point.x * sin(a))
        }

        // MARK: Torso
        let shoulderW = L(.shoulderWidth), bustW = L(.bustWidth), underbustW = L(.underbustWidth)
        let waistW = L(.waistWidth), highHipW = L(.highHipWidth), hipW = L(.hipWidth), neckW = L(.neckWidth)
        let sideProfile: [(CGFloat, CGFloat)] = [
            (L(.neckBase) - 0.004 * H, neckW / 2),
            (L(.neckBase) + (L(.shoulderLine) - L(.neckBase)) * 0.55, shoulderW * 0.33),
            (L(.shoulderLine) + 0.004 * H, shoulderW / 2),
            (L(.shoulderLine) + 0.030 * H, shoulderW / 2 * 0.97),
            (L(.shoulderLine) + (L(.bustLine) - L(.shoulderLine)) * 0.62, max(bustW * 0.47, underbustW / 2)),
            (L(.bustLine), bustW / 2),
            (L(.underbustLine), underbustW / 2),
            (L(.waistLine), waistW / 2),
            (L(.highHipLine), highHipW / 2),
            (L(.hipLine), hipW / 2)
        ]
        let leftSide = sideProfile.map { deform(CGPoint(x: -$0.1, y: $0.0)) }
        let rightSide = sideProfile.map { deform(CGPoint(x: $0.1, y: $0.0)) }
        let crotchPoint = deform(CGPoint(x: 0, y: L(.crotch) + 0.008 * H))
        let torso = CGMutablePath()
        torso.move(to: leftSide[0])
        addSmooth(torso, through: leftSide)
        // Below the hip line the legs carry the outline; the torso tucks in to the crotch so its
        // lower corners never stick out past the thighs (that left a notch in the walking pose).
        let tuckY = (L(.hipLine) + L(.crotch)) / 2 + 0.01 * H
        torso.addQuadCurve(to: crotchPoint, control: deform(CGPoint(x: -hipW / 2 * 0.8, y: tuckY)))
        torso.addQuadCurve(to: rightSide.last!, control: deform(CGPoint(x: hipW / 2 * 0.8, y: tuckY)))
        addSmooth(torso, through: Array(rightSide.reversed()))
        torso.closeSubpath()

        // MARK: Head and neck
        let headH = L(.chin), headW = L(.headWidth)
        let head = CGPath(ellipseIn: CGRect(x: -headW / 2, y: 0, width: headW, height: headH * 1.02), transform: nil)
        let neck = CGMutablePath()
        let neckCorners = [
            deform(CGPoint(x: -neckW / 2 * 0.92, y: headH * 0.82)),
            deform(CGPoint(x: neckW / 2 * 0.92, y: headH * 0.82)),
            deform(CGPoint(x: neckW / 2, y: L(.neckBase) + 0.012 * H)),
            deform(CGPoint(x: -neckW / 2, y: L(.neckBase) + 0.012 * H))
        ]
        neck.addLines(between: neckCorners)
        neck.closeSubpath()

        // MARK: Legs
        let thighW = L(.thighWidth), kneeW = L(.kneeWidth), calfW = L(.calfWidth), ankleW = L(.ankleWidth)
        let ankleY = L(.ankle), kneeY = L(.knee)
        func legStations(side: CGFloat, hip: CGPoint, knee: CGPoint, ankle: CGPoint) -> [(CGPoint, CGFloat)] {
            let upper = lerpPoint(hip, knee, 0.22)
            let mid = lerpPoint(hip, knee, 0.6)
            let calf = lerpPoint(knee, ankle, 0.28)
            let lowCalf = lerpPoint(knee, ankle, 0.65)
            return [
                (hip, hipW * 0.5),
                (upper, max(thighW, hipW * 0.44)),
                (mid, (thighW + kneeW) / 2 * 1.04),
                (knee, kneeW),
                (calf, calfW),
                (lowCalf, (calfW + ankleW) / 2),
                (ankle, ankleW)
            ]
        }
        var legs: [CGPath] = []
        var keypoints: [PoseKeypoint: CGPoint] = [:]
        for side in [CGFloat(-1), 1] {
            let hipJoint = deform(CGPoint(x: side * hipW * 0.245, y: L(.hipLine)))
            let standingKnee = CGPoint(x: side * max(hipW * 0.19, kneeW * 0.62), y: kneeY)
            let standingAnkle = CGPoint(x: side * max(hipW * 0.15, ankleW * 0.75), y: ankleY)
            let thighLength = distance(CGPoint(x: side * hipW * 0.245, y: L(.hipLine)), standingKnee)
            let shinLength = distance(standingKnee, standingAnkle)
            var knee = standingKnee
            var ankle = standingAnkle
            var toeDirection = CGPoint(x: side * 0.12, y: 1)
            if walking {
                if side < 0 {
                    // Weight leg: the ankle sits under the pit of the neck.
                    ankle = CGPoint(x: -ankleW * 0.25, y: ankleY)
                    knee = solveKnee(hip: hipJoint, ankle: ankle, thigh: thighLength, shin: shinLength, bendTowardX: 1)
                } else {
                    // Free leg: stepped out and lifted a little, knee relaxed toward the center.
                    ankle = CGPoint(x: hipW * 0.50, y: ankleY - 0.03 * H)
                    knee = solveKnee(hip: hipJoint, ankle: ankle, thigh: thighLength, shin: shinLength, bendTowardX: -1)
                    toeDirection = CGPoint(x: 0.3, y: 1)
                }
            } else {
                knee = CGPoint(x: hipJoint.x + (standingKnee.x - side * hipW * 0.245) , y: kneeY)
            }
            let leg = limbPath(legStations(side: side, hip: hipJoint, knee: knee, ankle: ankle))
            // The rounded toe must stay on the floor line (y = H), so stop the centerline short of it.
            let footLength = max(H - ankleY - ankleW * 0.3, 1)
            let toe = CGPoint(x: ankle.x + toeDirection.x * footLength * 0.5, y: ankle.y + footLength)
            let foot = limbPath([
                (ankle, ankleW),
                (lerpPoint(ankle, toe, 0.45), ankleW * 1.12),
                (toe, ankleW * 0.5)
            ])
            legs.append(leg.union(foot))
            if side < 0 {
                keypoints[.rightHip] = hipJoint; keypoints[.rightKnee] = knee; keypoints[.rightAnkle] = ankle
            } else {
                keypoints[.leftHip] = hipJoint; keypoints[.leftKnee] = knee; keypoints[.leftAnkle] = ankle
            }
        }

        // MARK: Arms
        let upperArmW = L(.upperArmWidth), wristW = L(.wristWidth), armLength = L(.armLength)
        var arms: [CGPath] = []
        for side in [CGFloat(-1), 1] {
            let joint = deform(CGPoint(x: side * (shoulderW / 2 - upperArmW * 0.55), y: L(.shoulderLine) + 0.014 * H))
            let upperLength = armLength * 0.54, foreLength = armLength * 0.46
            let reach = max(min(L(.hipLine), joint.y + armLength) - joint.y, 1)
            let hipEdge = abs(deform(CGPoint(x: side * hipW / 2, y: L(.hipLine))).x)
            let needed = (hipEdge + upperArmW * 0.45 + 0.008 * H - abs(joint.x)) / reach
            var swing = max(6 * CGFloat.pi / 180, atan(max(needed, 0)))
            if walking && side > 0 { swing += 5 * .pi / 180 }
            let elbow = CGPoint(x: joint.x + side * sin(swing) * upperLength, y: joint.y + cos(swing) * upperLength)
            let foreSwing = swing + 4 * .pi / 180
            let wrist = CGPoint(x: elbow.x + side * sin(foreSwing) * foreLength, y: elbow.y + cos(foreSwing) * foreLength)
            let arm = limbPath([
                (joint, upperArmW * 1.3),
                (lerpPoint(joint, elbow, 0.5), upperArmW),
                (elbow, upperArmW * 0.78),
                (lerpPoint(elbow, wrist, 0.25), upperArmW * 0.84),
                (wrist, wristW)
            ])
            let handLength = armLength * 0.30
            let fingertips = CGPoint(x: wrist.x + side * sin(foreSwing) * handLength, y: wrist.y + cos(foreSwing) * handLength)
            let hand = limbPath([
                (wrist, wristW),
                (lerpPoint(wrist, fingertips, 0.45), wristW * 1.45),
                (fingertips, wristW * 0.55)
            ])
            arms.append(arm.union(hand))
            if side < 0 {
                keypoints[.rightShoulder] = joint; keypoints[.rightElbow] = elbow; keypoints[.rightWrist] = wrist
            } else {
                keypoints[.leftShoulder] = joint; keypoints[.leftElbow] = elbow; keypoints[.leftWrist] = wrist
            }
        }

        var body: CGPath = torso.union(neck).union(head)
        for leg in legs { body = body.union(leg) }

        // MARK: Keypoints for pose maps
        keypoints[.neck] = deform(CGPoint(x: 0, y: L(.shoulderLine)))
        keypoints[.nose] = CGPoint(x: 0, y: headH * 0.62)
        keypoints[.rightEye] = CGPoint(x: -headW * 0.2, y: headH * 0.48)
        keypoints[.leftEye] = CGPoint(x: headW * 0.2, y: headH * 0.48)
        keypoints[.rightEar] = CGPoint(x: -headW * 0.48, y: headH * 0.52)
        keypoints[.leftEar] = CGPoint(x: headW * 0.48, y: headH * 0.52)

        // MARK: Guides
        var guides: [GuideStroke] = []
        let center = CGMutablePath()
        let centerLevels = stride(from: L(.neckBase), through: L(.crotch), by: 6).map { deform(CGPoint(x: 0, y: $0)) }
        center.addLines(between: centerLevels)
        guides.append(GuideStroke(kind: .centerLine, path: center))
        for key in [ProportionKey.bustLine, .waistLine, .highHipLine, .hipLine] {
            let line = CGMutablePath()
            line.move(to: deform(CGPoint(x: -0.25 * H, y: L(key))))
            line.addLine(to: deform(CGPoint(x: 0.25 * H, y: L(key))))
            guides.append(GuideStroke(kind: .levelLine, path: line))
        }
        for side in [CGFloat(-1), 1] {
            let princess = CGMutablePath()
            let apexX = view == .front ? bustW * 0.24 : bustW * 0.27
            let points = [
                deform(CGPoint(x: side * shoulderW * 0.29, y: L(.neckBase) + (L(.shoulderLine) - L(.neckBase)) * 0.7)),
                deform(CGPoint(x: side * apexX, y: L(.bustLine))),
                deform(CGPoint(x: side * waistW * 0.27, y: L(.waistLine))),
                deform(CGPoint(x: side * hipW * 0.28, y: L(.hipLine)))
            ]
            princess.move(to: points[0])
            addSmooth(princess, through: points)
            guides.append(GuideStroke(kind: .princessLine, path: princess))
            if view == .front {
                let apex = deform(CGPoint(x: side * apexX, y: L(.bustLine)))
                guides.append(GuideStroke(kind: .apex, path: CGPath(ellipseIn: CGRect(x: apex.x - 3, y: apex.y - 3, width: 6, height: 6), transform: nil)))
            } else {
                // Shoulder blade, seat curve and back of the knee.
                let blade = CGMutablePath()
                let bladeTop = deform(CGPoint(x: side * bustW * 0.12, y: L(.shoulderLine) + 0.03 * H))
                let bladeBottom = deform(CGPoint(x: side * bustW * 0.30, y: L(.bustLine) - 0.01 * H))
                blade.move(to: bladeTop)
                blade.addQuadCurve(to: bladeBottom, control: CGPoint(x: bladeTop.x + side * bustW * 0.02, y: bladeBottom.y))
                guides.append(GuideStroke(kind: .backDetail, path: blade))
                let seat = CGMutablePath()
                let inner = deform(CGPoint(x: side * 0.004 * H, y: L(.crotch) + 0.002 * H))
                let outer = deform(CGPoint(x: side * hipW * 0.40, y: L(.crotch) - 0.006 * H))
                seat.move(to: inner)
                seat.addQuadCurve(to: outer, control: CGPoint(x: (inner.x + outer.x) / 2, y: inner.y + 0.022 * H))
                guides.append(GuideStroke(kind: .backDetail, path: seat))
                if let knee = keypoints[side < 0 ? .rightKnee : .leftKnee] {
                    let crease = CGMutablePath()
                    crease.move(to: CGPoint(x: knee.x - kneeW * 0.3, y: knee.y + 0.004 * H))
                    crease.addQuadCurve(to: CGPoint(x: knee.x + kneeW * 0.3, y: knee.y + 0.004 * H), control: CGPoint(x: knee.x, y: knee.y + 0.012 * H))
                    guides.append(GuideStroke(kind: .backDetail, path: crease))
                }
            }
        }
        if view == .front {
            let face = CGMutablePath()
            face.move(to: CGPoint(x: 0, y: headH * 0.12))
            face.addLine(to: CGPoint(x: 0, y: headH * 0.95))
            face.move(to: CGPoint(x: -headW * 0.42, y: headH * 0.48))
            face.addLine(to: CGPoint(x: headW * 0.42, y: headH * 0.48))
            guides.append(GuideStroke(kind: .faceGuide, path: face))
        } else {
            let nape = CGMutablePath()
            nape.move(to: CGPoint(x: -neckW * 0.25, y: L(.neckBase) - 0.004 * H))
            nape.addQuadCurve(to: CGPoint(x: neckW * 0.25, y: L(.neckBase) - 0.004 * H), control: CGPoint(x: 0, y: L(.neckBase) + 0.006 * H))
            guides.append(GuideStroke(kind: .backDetail, path: nape))
        }

        var levels: [ProportionKey: CGFloat] = [:]
        for key in ProportionKey.levels { levels[key] = L(key) }

        var figure = CroquisFigure(view: view, height: H, body: body, arms: arms, guides: guides, keypoints: keypoints, levels: levels)
        if view == .back {
            // The back is the same body seen from behind: mirror it so the same physical side stays the weight leg.
            figure = mirrored(figure)
        }
        return figure
    }

    static func mirrored(_ figure: CroquisFigure) -> CroquisFigure {
        var transform = CGAffineTransform(scaleX: -1, y: 1)
        var result = figure
        result.body = figure.body.copy(using: &transform) ?? figure.body
        result.arms = figure.arms.map { $0.copy(using: &transform) ?? $0 }
        // Back-view guides were built in front coordinates; mirror them with the body.
        result.guides = figure.guides.map { GuideStroke(kind: $0.kind, path: $0.path.copy(using: &transform) ?? $0.path) }
        var points: [PoseKeypoint: CGPoint] = [:]
        for (key, point) in figure.keypoints { points[key] = CGPoint(x: -point.x, y: point.y) }
        // Seen from behind, the face keypoints are hidden.
        points[.nose] = nil; points[.rightEye] = nil; points[.leftEye] = nil
        result.keypoints = points
        return result
    }

    // MARK: - Path helpers

    /// A smooth closed limb outline through stations of (center point, width).
    static func limbPath(_ stations: [(CGPoint, CGFloat)]) -> CGPath {
        let path = CGMutablePath()
        let count = stations.count
        guard count >= 2 else { return path }
        var left: [CGPoint] = [], right: [CGPoint] = [], tangents: [CGPoint] = []
        for index in 0..<count {
            let before = stations[max(index - 1, 0)].0
            let after = stations[min(index + 1, count - 1)].0
            let tangent = normalized(CGPoint(x: after.x - before.x, y: after.y - before.y))
            let normal = CGPoint(x: -tangent.y, y: tangent.x)
            let (point, width) = stations[index]
            left.append(CGPoint(x: point.x + normal.x * width / 2, y: point.y + normal.y * width / 2))
            right.append(CGPoint(x: point.x - normal.x * width / 2, y: point.y - normal.y * width / 2))
            tangents.append(tangent)
        }
        path.move(to: left[0])
        addSmooth(path, through: left)
        let end = stations[count - 1]
        path.addQuadCurve(to: right[count - 1], control: CGPoint(x: end.0.x + tangents[count - 1].x * end.1 * 0.7, y: end.0.y + tangents[count - 1].y * end.1 * 0.7))
        addSmooth(path, through: Array(right.reversed()))
        let start = stations[0]
        path.addQuadCurve(to: left[0], control: CGPoint(x: start.0.x - tangents[0].x * start.1 * 0.7, y: start.0.y - tangents[0].y * start.1 * 0.7))
        path.closeSubpath()
        return path
    }

    /// Catmull-Rom spline through the points; the path must already be at points[0].
    static func addSmooth(_ path: CGMutablePath, through points: [CGPoint]) {
        guard points.count >= 2 else { return }
        for index in 0..<(points.count - 1) {
            let p0 = points[max(index - 1, 0)], p1 = points[index], p2 = points[index + 1], p3 = points[min(index + 2, points.count - 1)]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
    }

    /// Two-bone solve: where the knee goes so the thigh and shin keep their lengths.
    static func solveKnee(hip: CGPoint, ankle: CGPoint, thigh: CGFloat, shin: CGFloat, bendTowardX: CGFloat) -> CGPoint {
        let span = distance(hip, ankle)
        let reach = min(span, thigh + shin - 0.01)
        guard span > 0.001 else { return hip }
        let along = (thigh * thigh - shin * shin + reach * reach) / (2 * reach)
        let offset = sqrt(max(thigh * thigh - along * along, 0))
        let direction = CGPoint(x: (ankle.x - hip.x) / span, y: (ankle.y - hip.y) / span)
        let base = CGPoint(x: hip.x + direction.x * along, y: hip.y + direction.y * along)
        var perpendicular = CGPoint(x: -direction.y, y: direction.x)
        if perpendicular.x * bendTowardX < 0 { perpendicular = CGPoint(x: -perpendicular.x, y: -perpendicular.y) }
        return CGPoint(x: base.x + perpendicular.x * offset, y: base.y + perpendicular.y * offset)
    }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * min(max(t, 0), 1) }
    static func smooth(_ t: CGFloat) -> CGFloat { let x = min(max(t, 0), 1); return x * x * (3 - 2 * x) }
    static func lerpPoint(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }
    static func normalized(_ v: CGPoint) -> CGPoint {
        let length = hypot(v.x, v.y)
        return length > 0 ? CGPoint(x: v.x / length, y: v.y / length) : CGPoint(x: 0, y: 1)
    }
}
