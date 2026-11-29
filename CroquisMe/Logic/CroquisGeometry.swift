import CoreGraphics
import Foundation

enum FigureSex: String, Codable, CaseIterable, Identifiable {
    case female
    case male

    var id: String { rawValue }

    var label: String {
        switch self {
        case .female: return "Female"
        case .male: return "Male"
        }
    }
}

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

/// An interior mark of the illustration: collarbone, bust, navel, knee, toes, spine, shoulder blade, gluteal fold.
/// `weight` is a fraction of the contour line weight.
struct FormLine {
    var path: CGPath
    var weight: CGFloat = 0.58
    /// "underbust", "glute", or "crotch" for the marks that stay when guides are off.
    var role: String = ""
}

/// A soft pool of deeper skin, an ellipse of radii `rx`/`ry` rotated by `angle` around `focus`.
struct FormShade {
    var focus: CGPoint
    var rx: CGFloat
    var ry: CGFloat
    var angle: CGFloat
    var strength: CGFloat
}

/// A finished figure in figure units: the top of the head is y = 0, the floor is y = `height`, the center is x = 0.
struct CroquisFigure {
    var view: FigureView
    var height: CGFloat
    var body: CGPath
    var arms: [CGPath]
    var guides: [GuideStroke]
    var formLines: [FormLine]
    var shades: [FormShade]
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

    static func make(proportions body: BodyProportions, mode: FigureMode, pose: FigurePose, view: FigureView, sex: FigureSex = .female) -> CroquisFigure {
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

        // MARK: Widths. These stay the person's measurements; nothing here borrows the reference figure's hourglass.
        let shoulderW = L(.shoulderWidth), bustW = L(.bustWidth), underbustW = L(.underbustWidth)
        let waistW = L(.waistWidth), highHipW = L(.highHipWidth), hipW = L(.hipWidth), neckW = L(.neckWidth)
        let headH = L(.chin), headW = L(.headWidth)
        let thighW = L(.thighWidth), kneeW = L(.kneeWidth), calfW = L(.calfWidth), ankleW = L(.ankleWidth)
        let ankleY = L(.ankle), kneeY = L(.knee)
        let upperArmW = L(.upperArmWidth), wristW = L(.wristWidth), armLength = L(.armLength)
        // Standing thigh, where the hip curve hands the outline to the leg.
        let yHipLine = L(.hipLine)
        let yHighLine = L(.highHipLine)
        let yWaistLine = L(.waistLine)
        let hipLocalX = hipW * 0.245
        let kneeLocalX = max(hipW * 0.19, kneeW * 0.62)
        let thighAlong: CGFloat = 0.14
        let yHandoff = yHipLine + (kneeY - yHipLine) * thighAlong
        // The fullest thigh on this pose. Never wider than the measured hip, so the hip stays the crest.
        let thighOuter = min(hipW / 2, hipLocalX + (kneeLocalX - hipLocalX) * thighAlong + thighW / 2)
        // An empty high hip stays on the average proportion, but that average must not
        // pinch the outline into a corner when the full hip is much wider.
        let highHipPinned = abs(body[.highHipWidth] - BodyProportions.average[.highHipWidth]) > 0.002
        // Outer half-width from the waist through the top of the thigh.
        // Vertical at the waist and at the measured hip, so the side sweeps out and
        // rounds over the hip into the thigh. The hip line is exactly hipW / 2.
        func outerHipHalf(at y: CGFloat) -> CGFloat {
            let hipHalf = hipW / 2
            let waistHalf = waistW / 2
            if y <= yWaistLine { return waistHalf }
            if y >= yHandoff { return thighOuter }
            func along(_ y0: CGFloat, _ x0: CGFloat, _ handleOut: CGFloat, _ y1: CGFloat, _ x1: CGFloat, _ handleIn: CGFloat, _ sampleY: CGFloat) -> CGFloat {
                var lo: CGFloat = 0
                var hi: CGFloat = 1
                for _ in 0..<16 {
                    let t = (lo + hi) / 2
                    let u = 1 - t
                    let yt = u * u * u * y0 + 3 * u * u * t * (y0 + handleOut) + 3 * u * t * t * (y1 - handleIn) + t * t * t * y1
                    if yt < sampleY { lo = t } else { hi = t }
                }
                let t = (lo + hi) / 2
                let u = 1 - t
                return u * u * u * x0 + 3 * u * u * t * x0 + 3 * u * t * t * x1 + t * t * t * x1
            }
            let rise = hipHalf - waistHalf
            if rise <= 0.5 {
                let t = min(max((y - yWaistLine) / max(yHipLine - yWaistLine, 1), 0), 1)
                return waistHalf + (hipHalf - waistHalf) * smooth(t)
            }
            if y <= yHipLine {
                let span = yHipLine - yWaistLine
                var half = along(yWaistLine, waistHalf, span * 0.42, yHipLine, hipHalf, span * 0.52, y)
                if highHipPinned {
                    let band = max(yHipLine - yHighLine, 1)
                    let d = abs(y - yHighLine) / band
                    if d < 1 {
                        let influence = 0.5 * (1 + cos(.pi * d))
                        let pinned = highHipW / 2
                        if pinned > half { half += (pinned - half) * influence }
                    }
                }
                return min(half, hipHalf)
            }
            let drop = yHandoff - yHipLine
            return along(yHipLine, hipHalf, drop * 0.58, yHandoff, thighOuter, drop * 0.30, y)
        }

        func torsoSide(_ side: CGFloat) -> [CGPoint] {
            let shoulderX = shoulderW / 2
            let bustX = bustW / 2
            let yNeck = L(.neckBase)
            let yShoulder = L(.shoulderLine)
            let yBust = L(.bustLine)
            let yUnder = L(.underbustLine)
            let yWaist = L(.waistLine)
            // The armpit sits inside the bust so the chest reads as volume without widening the measured bust.
            let armpitX = min(bustX * 0.90, shoulderX * 0.74)
            var stations: [(CGFloat, CGFloat)] = [
                (headH * 0.78, neckW * 0.42),
                // Neck base is the measured front width (circumference / 3.1).
                (yNeck, neckW * 0.50),
                // The arm draws the shoulder. Keep the torso inside that curve.
                (lerp(yNeck, yShoulder, 0.7), shoulderX * 0.28),
                (yShoulder + 0.014 * H, shoulderX * 0.34),
                (yShoulder + 0.046 * H, max(armpitX * 0.9, bustX * 0.64)),
                (lerp(yShoulder, yBust, 0.58), bustX * 0.97),
                (yBust, bustX),
                (lerp(yBust, yUnder, 0.5), (bustW + underbustW) / 4),
                (yUnder, underbustW / 2),
                (lerp(yUnder, yWaist, 0.55), (underbustW + waistW) / 4),
                (yWaist, waistW / 2)
            ]
            // One sample sits on the hip line at exactly half the measured hip.
            let steps = 22
            var hipSample = stations.count
            for step in 1...steps {
                let y = yWaist + (yHandoff - yWaist) * CGFloat(step) / CGFloat(steps)
                stations.append((y, outerHipHalf(at: y)))
                if abs(y - yHipLine) < abs(stations[hipSample].0 - yHipLine) {
                    hipSample = stations.count - 1
                }
            }
            stations[hipSample] = (yHipLine, hipW / 2)
            stations.sort { $0.0 < $1.0 }
            return stations.map { deform(CGPoint(x: side * $0.1, y: $0.0)) }
        }

        struct BuiltLeg {
            var side: CGFloat
            var hip: CGPoint
            var knee: CGPoint
            var ankle: CGPoint
            var path: CGPath
            var toe: CGPath
            var kneeMark: CGPath
        }

        /// Continues a leg edge onto the floor. The first control stays on the leg's tangent,
        /// the second sits on the floor, so the ankle rounds into the sole instead of turning a corner.
        func roundOntoSole(from ankleEdge: CGPoint, tangent: CGPoint, toe: CGPoint, corner: CGPoint, soleY: CGFloat) -> (lead: CGPoint, toe: CGPoint, corner: CGPoint) {
            let room = max(soleY - ankleEdge.y, 1)
            let step = tangent.y > 0.08 ? min(room * 0.42, room / tangent.y) : room * 0.42
            let lead = CGPoint(
                x: ankleEdge.x + tangent.x * step,
                y: min(ankleEdge.y + tangent.y * step, soleY)
            )
            return (lead, CGPoint(x: toe.x, y: soleY), CGPoint(x: corner.x, y: soleY))
        }

        func outwardNormal(from: CGPoint, to: CGPoint, side: CGFloat) -> CGPoint {
            let tangent = normalized(CGPoint(x: to.x - from.x, y: to.y - from.y))
            var normal = CGPoint(x: -tangent.y, y: tangent.x)
            if normal.x * side < 0 { normal = CGPoint(x: -normal.x, y: -normal.y) }
            return normal
        }

        var builtLegs: [BuiltLeg] = []
        var keypoints: [PoseKeypoint: CGPoint] = [:]
        for side in [CGFloat(-1), 1] {
            let hipJoint = deform(CGPoint(x: side * hipW * 0.245, y: L(.hipLine)))
            let standingKnee = CGPoint(x: side * max(hipW * 0.19, kneeW * 0.62), y: kneeY)
            let standingAnkle = CGPoint(x: side * max(hipW * 0.15, ankleW * 0.75), y: ankleY)
            let thighLength = distance(CGPoint(x: side * hipW * 0.245, y: L(.hipLine)), standingKnee)
            let shinLength = distance(standingKnee, standingAnkle)
            var knee = standingKnee
            var ankle = standingAnkle
            if walking {
                if side < 0 {
                    // Weight leg: the ankle sits under the pit of the neck.
                    ankle = CGPoint(x: -ankleW * 0.25, y: ankleY)
                    knee = solveKnee(hip: hipJoint, ankle: ankle, thigh: thighLength, shin: shinLength, bendTowardX: 1)
                } else {
                    // Free leg: stepped out and lifted a little, knee relaxed toward the center.
                    ankle = CGPoint(x: hipW * 0.50, y: ankleY - 0.03 * H)
                    knee = solveKnee(hip: hipJoint, ankle: ankle, thigh: thighLength, shin: shinLength, bendTowardX: -1)
                }
            } else {
                knee = CGPoint(x: hipJoint.x + (standingKnee.x - side * hipW * 0.245), y: kneeY)
            }

            // Thigh tape is the fullest part of the thigh. The hip outline belongs to the torso
            // until the handoff, so the leg must not add a second edge there.
            let thighFull = thighW
            let stations: [(CGPoint, CGFloat)] = [
                (hipJoint, hipW * 0.52),
                (lerpPoint(hipJoint, knee, thighAlong), thighFull),
                (lerpPoint(hipJoint, knee, 0.42), (thighFull + kneeW) * 0.5),
                (lerpPoint(hipJoint, knee, 0.78), kneeW * 0.96),
                (knee, kneeW),
                (lerpPoint(knee, ankle, 0.14), min(kneeW, calfW) * 0.88),
                (lerpPoint(knee, ankle, 0.38), calfW),
                (lerpPoint(knee, ankle, 0.62), max(ankleW * 1.22, calfW * 0.78)),
                (lerpPoint(knee, ankle, 0.84), ankleW * 1.04),
                (ankle, ankleW)
            ]
            let planted = abs(ankle.y - ankleY) < 1.5
            let footDrop = max(H - ankleY, ankleW)
            let soleY = min(planted ? H : ankle.y + footDrop, H)
            let edges = limbEdges(stations)
            var outerEdge = side > 0 ? edges.right : edges.left
            let innerEdge = side > 0 ? edges.left : edges.right
            // Keep the outer thigh inside the torso arc above the handoff, and on the
            // arc at the handoff, so the union does not add a second corner.
            if !walking {
                let span = max(yHandoff - yHipLine, 1)
                for index in outerEdge.indices {
                    let point = outerEdge[index]
                    if point.y > yHandoff + 8 { continue }
                    let closeness = min(max((yHandoff - point.y) / span, 0), 1)
                    let inset = point.y >= yHandoff ? 0 : (0.8 + 2.2 * closeness)
                    let limit = outerHipHalf(at: min(point.y, yHandoff)) - inset
                    if side > 0, point.x > limit { outerEdge[index].x = limit }
                    if side < 0, point.x < -limit { outerEdge[index].x = -limit }
                }
            }
            let down = normalized(CGPoint(x: ankle.x - knee.x, y: ankle.y - knee.y))
            var out = CGPoint(x: -down.y, y: down.x)
            if out.x * side < 0 { out = CGPoint(x: -out.x, y: -out.y) }
            let half = max(ankleW / 2, 2)
            let alongFloor = down.y > 0.2 ? (soleY - ankle.y) / down.y : max(soleY - ankle.y, half)
            func floorPoint(_ lateral: CGFloat) -> CGPoint {
                CGPoint(x: ankle.x + down.x * alongFloor + out.x * lateral, y: soleY)
            }
            let outerAnkle = outerEdge[outerEdge.count - 1]
            let innerAnkle = innerEdge[innerEdge.count - 1]
            let outerTangent = normalized(CGPoint(
                x: outerAnkle.x - outerEdge[outerEdge.count - 2].x,
                y: outerAnkle.y - outerEdge[outerEdge.count - 2].y
            ))
            let innerTangent = normalized(CGPoint(
                x: innerAnkle.x - innerEdge[innerEdge.count - 2].x,
                y: innerAnkle.y - innerEdge[innerEdge.count - 2].y
            ))
            let outerToe = floorPoint(half * 0.25)
            let innerToe = floorPoint(-half * 0.45)
            let outerTurn = roundOntoSole(
                from: outerAnkle, tangent: outerTangent, toe: outerToe,
                corner: floorPoint(half * 1.35), soleY: soleY
            )
            let innerTurn = roundOntoSole(
                from: innerAnkle, tangent: innerTangent, toe: innerToe,
                corner: floorPoint(-half * 1.05), soleY: soleY
            )
            let legPath = CGMutablePath()
            legPath.move(to: outerEdge[0])
            addSmooth(legPath, through: outerEdge)
            legPath.addCurve(to: outerTurn.toe, control1: outerTurn.lead, control2: outerTurn.corner)
            legPath.addQuadCurve(
                to: innerTurn.toe,
                control: CGPoint(x: (outerTurn.toe.x + innerTurn.toe.x) / 2, y: soleY)
            )
            // Climb back up the inner ankle. control1 stays on the floor so the sole doesn't kink,
            // control2 is the inner leg's own tangent.
            let innerRoom = max(soleY - innerAnkle.y, 1)
            let innerStep = innerTangent.y > 0.08 ? min(innerRoom * 0.42, innerRoom / innerTangent.y) : innerRoom * 0.42
            let innerLead = CGPoint(
                x: innerAnkle.x + innerTangent.x * innerStep,
                y: min(innerAnkle.y + innerTangent.y * innerStep, soleY)
            )
            let soleDir = normalized(CGPoint(x: innerTurn.toe.x - outerTurn.toe.x, y: 0))
            legPath.addCurve(
                to: innerAnkle,
                control1: CGPoint(x: innerTurn.toe.x + soleDir.x * half * 0.7, y: soleY),
                control2: innerLead
            )
            addSmooth(legPath, through: Array(innerEdge.reversed()))
            // Close across the top of the thigh inside the pelvis. Rising above the
            // hip would stick out of the torso and turn into a shelf.
            let innerTop = innerEdge[0]
            let outerTop = outerEdge[0]
            let topY = min(innerTop.y, outerTop.y)
            let spanX = outerTop.x - innerTop.x
            legPath.addCurve(
                to: outerTop,
                control1: CGPoint(x: innerTop.x + spanX * 0.25, y: topY),
                control2: CGPoint(x: innerTop.x + spanX * 0.75, y: topY)
            )
            legPath.closeSubpath()
            let toe = CGMutablePath()
            let toeLift = max(alongFloor * 0.22, half * 0.35)
            toe.move(to: CGPoint(x: floorPoint(half * 0.55).x - down.x * toeLift, y: soleY - down.y * toeLift))
            toe.addQuadCurve(
                to: CGPoint(x: floorPoint(-half * 0.15).x - down.x * toeLift, y: soleY - down.y * toeLift),
                control: CGPoint(x: floorPoint(half * 0.2).x - down.x * toeLift * 0.7, y: soleY - down.y * toeLift * 0.7)
            )

            let legTangent = normalized(CGPoint(x: ankle.x - hipJoint.x, y: ankle.y - hipJoint.y))
            var legAcross = CGPoint(x: -legTangent.y, y: legTangent.x)
            if legAcross.x * side < 0 { legAcross = CGPoint(x: -legAcross.x, y: -legAcross.y) }
            let mark = CGMutablePath()
            let cap = max(kneeW * 0.28, 4)
            if view == .front {
                mark.move(to: CGPoint(x: knee.x - legAcross.x * cap, y: knee.y - legAcross.y * cap))
                mark.addQuadCurve(
                    to: CGPoint(x: knee.x + legAcross.x * cap, y: knee.y + legAcross.y * cap),
                    control: CGPoint(x: knee.x - legTangent.x * cap * 0.7, y: knee.y - legTangent.y * cap * 0.7)
                )
            } else {
                mark.move(to: CGPoint(x: knee.x - legAcross.x * cap, y: knee.y - legAcross.y * cap))
                mark.addQuadCurve(
                    to: CGPoint(x: knee.x + legAcross.x * cap, y: knee.y + legAcross.y * cap),
                    control: CGPoint(x: knee.x + legTangent.x * cap * 0.85, y: knee.y + legTangent.y * cap * 0.85)
                )
            }

            builtLegs.append(BuiltLeg(side: side, hip: hipJoint, knee: knee, ankle: ankle, path: legPath, toe: toe, kneeMark: mark))
            if side < 0 {
                keypoints[.rightHip] = hipJoint; keypoints[.rightKnee] = knee; keypoints[.rightAnkle] = ankle
            } else {
                keypoints[.leftHip] = hipJoint; keypoints[.leftKnee] = knee; keypoints[.leftAnkle] = ankle
            }
        }

        let torso = CGMutablePath()
        let leftTorso = torsoSide(-1)
        let rightTorso = torsoSide(1)
        torso.move(to: leftTorso[0])
        addSmooth(torso, through: leftTorso)
        let endHalf = outerHipHalf(at: yHandoff)
        let crotch = deform(CGPoint(x: 0, y: L(.crotch) + 0.006 * H))
        // At the handoff the outline turns the corner over to the leg.
        // This close bends inward, inside the thigh, so it cannot add a hip point.
        torso.addCurve(
            to: crotch,
            control1: deform(CGPoint(x: -endHalf * 0.62, y: yHandoff + 0.012 * H)),
            control2: deform(CGPoint(x: -hipW * 0.10, y: L(.crotch)))
        )
        torso.addCurve(
            to: rightTorso.last!,
            control1: deform(CGPoint(x: hipW * 0.10, y: L(.crotch))),
            control2: deform(CGPoint(x: endHalf * 0.62, y: yHandoff + 0.012 * H))
        )
        addSmooth(torso, through: Array(rightTorso.reversed()))
        torso.closeSubpath()

        var headTransform = CGAffineTransform.identity
        let head = CGPath(ellipseIn: CGRect(x: -headW / 2, y: 0, width: headW, height: headH * 1.02), transform: &headTransform)
        var body: CGPath = torso.union(head)
        for leg in builtLegs { body = body.union(leg.path) }

        // MARK: Arms. The shoulder slope is the arm's own contour, so it meets the neck as one curve.
        var arms: [CGPath] = []
        var formLines: [FormLine] = []
        for side in [CGFloat(-1), 1] {
            let shoulderX = shoulderW / 2
            let yNeck = L(.neckBase)
            let yShoulder = L(.shoulderLine)
            let joint = deform(CGPoint(x: side * (shoulderX * 0.96 - upperArmW * 0.52), y: yShoulder + upperArmW * 0.22))
            let upperLength = armLength * 0.54
            let foreLength = armLength * 0.46
            var swing = 5 * CGFloat.pi / 180
            let clearance = upperArmW * 0.58 + 0.006 * H
            for (y, edge) in [(L(.bustLine), bustW / 2), (L(.waistLine), waistW / 2), (L(.hipLine), hipW / 2)] {
                let alongY = y - joint.y
                guard alongY > 8 else { continue }
                let edgeX = abs(deform(CGPoint(x: side * edge, y: y)).x)
                let needed = max(0, (edgeX + clearance - abs(joint.x)) / alongY)
                swing = max(swing, atan(needed))
            }
            if walking && side > 0 { swing += 3 * .pi / 180 }
            swing = min(swing, 14 * .pi / 180)
            let elbow = CGPoint(x: joint.x + side * sin(swing) * upperLength, y: joint.y + cos(swing) * upperLength)
            let foreSwing = swing + 2 * .pi / 180
            let wrist = CGPoint(x: elbow.x + side * sin(foreSwing) * foreLength, y: elbow.y + cos(foreSwing) * foreLength)
            let edges = limbEdges([
                (lerpPoint(joint, elbow, 0.16), upperArmW * 1.02),
                (lerpPoint(joint, elbow, 0.50), upperArmW * 0.92),
                (lerpPoint(joint, elbow, 0.84), upperArmW * 0.78),
                (elbow, upperArmW * 0.72),
                (lerpPoint(elbow, wrist, 0.42), max(upperArmW * 0.58, wristW * 1.4)),
                (lerpPoint(elbow, wrist, 0.78), wristW * 1.18),
                (wrist, wristW * 0.95)
            ])
            let outerHang = side > 0 ? edges.right : edges.left
            let innerHang = side > 0 ? edges.left : edges.right
            // The shoulder point is the measured shoulder width. The neck join sits on the neck base.
            let neckJoin = deform(CGPoint(x: side * neckW * 0.50, y: yNeck))
            let shoulderTip = deform(CGPoint(x: side * shoulderX, y: yShoulder + 0.008 * H))
            let arrive = outerHang[0]
            let armpit = deform(CGPoint(x: side * min(shoulderX * 0.42, bustW * 0.46), y: yShoulder + upperArmW * 0.55))

            let alongArm = normalized(CGPoint(x: wrist.x - elbow.x, y: wrist.y - elbow.y))
            var outward = CGPoint(x: -alongArm.y, y: alongArm.x)
            if outward.x * side < 0 { outward = CGPoint(x: -outward.x, y: -outward.y) }
            let span = max(wristW * 2.4, armLength * 0.18)
            let handW = max(wristW, 1)
            func at(_ alongUnits: CGFloat, _ lateral: CGFloat) -> CGPoint {
                CGPoint(
                    x: wrist.x + alongArm.x * alongUnits + outward.x * lateral,
                    y: wrist.y + alongArm.y * alongUnits + outward.y * lateral
                )
            }
            // An oval past the wrist, with a soft thumb bulge. Sampled densely so the spline cannot kink.
            var handPoints: [CGPoint] = []
            let rx = span * 0.34
            let ry = handW * 0.66
            let handSteps = 16
            for step in 0...handSteps {
                let t = CGFloat(step) / CGFloat(handSteps)
                let angle = 2.15 - t * 4.5
                var localOut = sin(angle) * ry
                let thumb = (angle + 1.05) / 0.4
                if thumb * thumb < 8 { localOut -= exp(-thumb * thumb) * handW * 0.24 }
                handPoints.append(at(span * 0.32 + cos(angle) * rx, localOut))
            }
            let drop = max(arrive.y - shoulderTip.y, upperArmW * 0.35)
            let armPath = CGMutablePath()
            armPath.move(to: neckJoin)
            // Vertical tangent at the measured shoulder, so the outline rounds through that width.
            armPath.addCurve(
                to: shoulderTip,
                control1: CGPoint(x: neckJoin.x, y: neckJoin.y + (shoulderTip.y - neckJoin.y) * 0.72),
                control2: CGPoint(x: shoulderTip.x, y: shoulderTip.y - drop * 0.45)
            )
            armPath.addCurve(
                to: arrive,
                control1: CGPoint(x: shoulderTip.x, y: shoulderTip.y + drop * 0.45),
                control2: CGPoint(x: arrive.x, y: arrive.y - min(drop * 0.35, upperArmW))
            )
            var rest: [CGPoint] = outerHang
            rest.append(contentsOf: handPoints)
            rest.append(contentsOf: innerHang.reversed())
            rest.append(armpit)
            addSmooth(armPath, through: rest)
            let buried = deform(CGPoint(x: side * neckW * 0.04, y: (neckJoin.y + armpit.y) * 0.5))
            armPath.addQuadCurve(to: neckJoin, control: buried)
            armPath.closeSubpath()
            arms.append(armPath)
            let wristLine = CGMutablePath()
            wristLine.move(to: at(handW * 0.04, handW * 0.32))
            wristLine.addQuadCurve(to: at(handW * 0.04, -handW * 0.32), control: at(handW * 0.14, 0))
            formLines.append(FormLine(path: wristLine, weight: 0.5))
            let crease = CGMutablePath()
            crease.move(to: CGPoint(x: elbow.x - outward.x * upperArmW * 0.16, y: elbow.y - outward.y * upperArmW * 0.16))
            crease.addQuadCurve(
                to: CGPoint(x: elbow.x + outward.x * upperArmW * 0.2, y: elbow.y + outward.y * upperArmW * 0.2),
                control: CGPoint(x: elbow.x + alongArm.x * upperArmW * 0.16, y: elbow.y + alongArm.y * upperArmW * 0.16)
            )
            formLines.append(FormLine(path: crease, weight: 0.4))
            if side < 0 {
                keypoints[.rightShoulder] = joint; keypoints[.rightElbow] = elbow; keypoints[.rightWrist] = wrist
            } else {
                keypoints[.leftShoulder] = joint; keypoints[.leftElbow] = elbow; keypoints[.leftWrist] = wrist
            }
        }

        // MARK: Form. Interior lines are the drawing. Guides, added below, stay an optional overlay.
        var shades: [FormShade] = []
        let yBust = L(.bustLine)
        let yUnder = L(.underbustLine)
        let yWaist = L(.waistLine)
        let bustDrop = max(yUnder - yBust, 0.012 * H)
        if view == .front {
            let notch = CGMutablePath()
            let notchL = deform(CGPoint(x: -neckW * 0.28, y: L(.neckBase) - 0.002 * H))
            let notchC = deform(CGPoint(x: 0, y: L(.neckBase) + 0.012 * H))
            let notchR = deform(CGPoint(x: neckW * 0.28, y: L(.neckBase) - 0.002 * H))
            notch.move(to: notchL)
            notch.addQuadCurve(to: notchR, control: notchC)
            formLines.append(FormLine(path: notch, weight: 0.62))
            for side in [CGFloat(-1), 1] {
                let clavicle = CGMutablePath()
                let start = deform(CGPoint(x: side * neckW * 0.42, y: L(.neckBase) + 0.002 * H))
                let tip = deform(CGPoint(x: side * shoulderW * 0.26, y: L(.shoulderLine) - 0.002 * H))
                clavicle.move(to: start)
                clavicle.addQuadCurve(to: tip, control: deform(CGPoint(x: side * shoulderW * 0.12, y: L(.neckBase) + 0.010 * H)))
                formLines.append(FormLine(path: clavicle, weight: 0.48))

                // The fold under each breast. Width and hang follow the bust tape.
                // A male chest uses the same bust width and has no cups.
                if sex == .female {
                    let fullness = min(max(bustW / max(underbustW, 1), 0.9), 1.55)
                    let bust = CGMutablePath()
                    let inner = deform(CGPoint(x: side * bustW * 0.05, y: yBust + bustDrop * 0.12))
                    let outer = deform(CGPoint(x: side * bustW * 0.44, y: yBust + bustDrop * 0.30))
                    let under = deform(CGPoint(x: side * bustW * 0.24, y: yBust + bustDrop * (0.72 + 0.28 * (fullness - 0.9))))
                    bust.move(to: inner)
                    bust.addQuadCurve(to: outer, control: under)
                    formLines.append(FormLine(path: bust, weight: 0.72, role: "underbust"))
                    shades.append(FormShade(
                        focus: deform(CGPoint(x: side * bustW * 0.22, y: yBust + bustDrop * 0.55)),
                        rx: bustW * 0.22,
                        ry: bustDrop * 0.48 * fullness,
                        angle: angle(at: yUnder),
                        strength: 1
                    ))
                }
            }
            let navel = CGMutablePath()
            let navelCenter = deform(CGPoint(x: 0, y: yWaist + 0.012 * H))
            navel.move(to: CGPoint(x: navelCenter.x - 4.5, y: navelCenter.y - 2))
            navel.addQuadCurve(to: CGPoint(x: navelCenter.x + 4.5, y: navelCenter.y - 2), control: CGPoint(x: navelCenter.x, y: navelCenter.y + 5))
            formLines.append(FormLine(path: navel, weight: 0.5))
            for leg in builtLegs {
                formLines.append(FormLine(path: leg.toe, weight: 0.55))
                formLines.append(FormLine(path: leg.kneeMark, weight: 0.5))
            }
        } else {
            let spine = CGMutablePath()
            let spinePoints = Array(stride(from: L(.neckBase) + 0.004 * H, through: yWaist, by: max(H * 0.035, 8))).map { deform(CGPoint(x: 0, y: $0)) }
            if let first = spinePoints.first {
                spine.move(to: first)
                addSmooth(spine, through: spinePoints)
                formLines.append(FormLine(path: spine, weight: 0.46))
            }
            for side in [CGFloat(-1), 1] {
                let blade = CGMutablePath()
                let bladeStart = deform(CGPoint(x: side * shoulderW * 0.12, y: L(.shoulderLine) + 0.020 * H))
                let bladeEnd = deform(CGPoint(x: side * bustW * 0.14, y: yBust - 0.008 * H))
                blade.move(to: bladeStart)
                blade.addQuadCurve(to: bladeEnd, control: deform(CGPoint(x: side * shoulderW * 0.30, y: L(.shoulderLine) + 0.058 * H)))
                formLines.append(FormLine(path: blade, weight: 0.44))

                // One cheek curve per side. The hip tape sets how wide it bows.
                let yHip = L(.hipLine)
                let yCrotch = L(.crotch)
                let cheek = CGMutablePath()
                let cheekTop = deform(CGPoint(x: side * hipW * 0.07, y: lerp(yHip, yCrotch, 0.22)))
                let cheekBow = deform(CGPoint(x: side * hipW * 0.40, y: lerp(yHip, yCrotch, 0.52)))
                let cheekLow = deform(CGPoint(x: side * hipW * 0.12, y: lerp(yHip, yCrotch, 0.80)))
                cheek.move(to: cheekTop)
                cheek.addQuadCurve(to: cheekLow, control: cheekBow)
                formLines.append(FormLine(path: cheek, weight: 0.7, role: "glute"))
                let foldY = lerp(yHip, yCrotch, 0.62)
                shades.append(FormShade(
                    focus: deform(CGPoint(x: side * hipW * 0.22, y: foldY)),
                    rx: hipW * 0.16,
                    ry: max(yCrotch - yHip, 0.02 * H) * 0.42,
                    angle: angle(at: foldY),
                    strength: 1
                ))
            }
            for leg in builtLegs {
                formLines.append(FormLine(path: leg.kneeMark, weight: 0.48))
                let achilles = CGMutablePath()
                achilles.move(to: CGPoint(x: leg.ankle.x, y: leg.ankle.y - ankleW * 0.05))
                achilles.addQuadCurve(
                    to: CGPoint(x: leg.ankle.x, y: leg.ankle.y + ankleW * 0.55),
                    control: CGPoint(x: leg.ankle.x + leg.side * ankleW * 0.08, y: leg.ankle.y + ankleW * 0.2)
                )
                formLines.append(FormLine(path: achilles, weight: 0.4))
            }
        }

        // One smooth seam where the legs meet the torso. No genital anatomy.
        let seam = CGMutablePath()
        let seamY = L(.crotch) - 0.004 * H
        seam.move(to: deform(CGPoint(x: -hipW * 0.16, y: seamY)))
        seam.addQuadCurve(
            to: deform(CGPoint(x: hipW * 0.16, y: seamY)),
            control: deform(CGPoint(x: 0, y: L(.crotch) + 0.010 * H))
        )
        formLines.append(FormLine(path: seam, weight: 0.58, role: "crotch"))

        let waistBand = max(L(.highHipLine) - L(.underbustLine), 0.04 * H)
        for side in [CGFloat(-1), 1] {
            shades.append(FormShade(
                focus: deform(CGPoint(x: side * waistW * 0.40, y: yWaist + waistBand * 0.02)),
                rx: max(waistW * 0.13, 0.010 * H),
                ry: max(waistBand * 0.14, 0.018 * H),
                angle: angle(at: yWaist),
                strength: 0.62
            ))
        }
        for leg in builtLegs {
            let dx = leg.knee.x - leg.hip.x
            let dy = leg.knee.y - leg.hip.y
            let focus = lerpPoint(leg.hip, leg.knee, 0.32)
            let inward = outwardNormal(from: leg.hip, to: leg.knee, side: leg.side)
            shades.append(FormShade(
                focus: CGPoint(x: focus.x - inward.x * thighW * 0.18, y: focus.y - inward.y * thighW * 0.18),
                rx: thighW * 0.20,
                ry: max(distance(leg.hip, leg.knee) * 0.30, thighW),
                angle: atan2(-dx, dy),
                strength: 0.85
            ))
        }

        // MARK: Guides. Pattern lines only. The face crosshair is not part of the drawing.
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
            }
        }

        keypoints[.neck] = deform(CGPoint(x: 0, y: L(.shoulderLine)))
        keypoints[.nose] = CGPoint(x: 0, y: headH * 0.62)
        keypoints[.rightEye] = CGPoint(x: -headW * 0.2, y: headH * 0.48)
        keypoints[.leftEye] = CGPoint(x: headW * 0.2, y: headH * 0.48)
        keypoints[.rightEar] = CGPoint(x: -headW * 0.48, y: headH * 0.52)
        keypoints[.leftEar] = CGPoint(x: headW * 0.48, y: headH * 0.52)

        var levels: [ProportionKey: CGFloat] = [:]
        for key in ProportionKey.levels { levels[key] = L(key) }

        var figure = CroquisFigure(
            view: view, height: H, body: body, arms: arms, guides: guides,
            formLines: formLines, shades: shades, keypoints: keypoints, levels: levels
        )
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
        // Back-view marks were built in front coordinates; mirror them with the body.
        result.guides = figure.guides.map { GuideStroke(kind: $0.kind, path: $0.path.copy(using: &transform) ?? $0.path) }
        result.formLines = figure.formLines.map { line in
            FormLine(path: line.path.copy(using: &transform) ?? line.path, weight: line.weight, role: line.role)
        }
        result.shades = figure.shades.map { shade in
            FormShade(focus: CGPoint(x: -shade.focus.x, y: shade.focus.y), rx: shade.rx, ry: shade.ry, angle: -shade.angle, strength: shade.strength)
        }
        var points: [PoseKeypoint: CGPoint] = [:]
        for (key, point) in figure.keypoints { points[key] = CGPoint(x: -point.x, y: point.y) }
        // Seen from behind, the face keypoints are hidden.
        points[.nose] = nil; points[.rightEye] = nil; points[.leftEye] = nil
        result.keypoints = points
        return result
    }

    // MARK: - Path helpers

    /// Offset edges of a limb. `left` is the normal side of the centerline.
    static func limbEdges(_ stations: [(CGPoint, CGFloat)]) -> (left: [CGPoint], right: [CGPoint]) {
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        let count = stations.count
        for index in 0..<count {
            let before = stations[max(index - 1, 0)].0
            let after = stations[min(index + 1, count - 1)].0
            let tangent = normalized(CGPoint(x: after.x - before.x, y: after.y - before.y))
            let normal = CGPoint(x: -tangent.y, y: tangent.x)
            let (point, width) = stations[index]
            left.append(CGPoint(x: point.x + normal.x * width / 2, y: point.y + normal.y * width / 2))
            right.append(CGPoint(x: point.x - normal.x * width / 2, y: point.y - normal.y * width / 2))
        }
        return (left, right)
    }

    /// A smooth closed limb outline through stations of (center point, width).
    /// Cap scales are fractions of the end width; 0.7 is a round end.
    static func limbPath(_ stations: [(CGPoint, CGFloat)], startCap: CGFloat = 0.7, endCap: CGFloat = 0.7) -> CGPath {
        let path = CGMutablePath()
        let count = stations.count
        guard count >= 2 else { return path }
        let edges = limbEdges(stations)
        var tangents: [CGPoint] = []
        for index in 0..<count {
            let before = stations[max(index - 1, 0)].0
            let after = stations[min(index + 1, count - 1)].0
            tangents.append(normalized(CGPoint(x: after.x - before.x, y: after.y - before.y)))
        }
        path.move(to: edges.left[0])
        addSmooth(path, through: edges.left)
        let end = stations[count - 1]
        path.addQuadCurve(
            to: edges.right[count - 1],
            control: CGPoint(x: end.0.x + tangents[count - 1].x * end.1 * endCap, y: end.0.y + tangents[count - 1].y * end.1 * endCap)
        )
        addSmooth(path, through: Array(edges.right.reversed()))
        let start = stations[0]
        path.addQuadCurve(
            to: edges.left[0],
            control: CGPoint(x: start.0.x - tangents[0].x * start.1 * startCap, y: start.0.y - tangents[0].y * start.1 * startCap)
        )
        path.closeSubpath()
        return path
    }

    /// A simple hand: a palm wider than the wrist, a thumb, and three rounded fingers.
    static func handPaths(wrist: CGPoint, along: CGPoint, outward: CGPoint, wristWidth: CGFloat, length: CGFloat) -> (outline: CGPath, details: [CGPath]) {
        let width = max(wristWidth, 1)
        let span = max(length, width * 2.3)
        func at(_ alongUnits: CGFloat, _ lateral: CGFloat) -> CGPoint {
            CGPoint(
                x: wrist.x + along.x * alongUnits + outward.x * lateral,
                y: wrist.y + along.y * alongUnits + outward.y * lateral
            )
        }
        // Round blobs only. Deep notches between fingers become spikes once the outline is stroked.
        let rotation = atan2(along.y, along.x)
        func blob(_ center: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ spin: CGFloat = 0) -> CGPath {
            let path = CGMutablePath()
            let steps = 28
            let angle = rotation + spin
            for step in 0...steps {
                let t = CGFloat(step) / CGFloat(steps) * 2 * .pi
                let lx = cos(t) * rx
                let ly = sin(t) * ry
                let point = CGPoint(
                    x: center.x + lx * cos(angle) - ly * sin(angle),
                    y: center.y + lx * sin(angle) + ly * cos(angle)
                )
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            return path
        }
        // Palm overlaps the fingers so each tip stays round and the gaps stay shallow.
        let palm = blob(at(span * 0.28, -width * 0.04), span * 0.26, width * 0.88)
        let thumb = blob(at(span * 0.16, -width * 0.58), span * 0.15, width * 0.30, -0.35)
        let fingerW = width * 0.19
        let index = blob(at(span * 0.52, -width * 0.32), span * 0.16, fingerW)
        let middle = blob(at(span * 0.56, 0), span * 0.18, fingerW)
        let ring = blob(at(span * 0.50, width * 0.32), span * 0.15, fingerW)
        let outline = palm.union(thumb).union(index).union(middle).union(ring)

        var details: [CGPath] = []
        let wristLine = CGMutablePath()
        wristLine.move(to: at(width * 0.02, width * 0.34))
        wristLine.addQuadCurve(to: at(width * 0.02, -width * 0.34), control: at(width * 0.12, 0))
        details.append(wristLine)
        return (outline, details)
    }

    /// Closed Catmull-Rom. Every joint keeps the same tangent on both sides, so the outline has no corners.
    static func addSmoothClosed(_ path: CGMutablePath, through points: [CGPoint]) {
        let count = points.count
        guard count >= 3 else { return }
        path.move(to: points[0])
        for index in 0..<count {
            let p0 = points[(index - 1 + count) % count]
            let p1 = points[index]
            let p2 = points[(index + 1) % count]
            let p3 = points[(index + 2) % count]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        path.closeSubpath()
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

    /// Full width of an outline where a horizontal line at `y` crosses it.
    static func width(of path: CGPath, atY y: CGFloat) -> CGFloat {
        final class Hits {
            var xs: [CGFloat] = []
            var current = CGPoint.zero
            var start = CGPoint.zero
        }
        let hits = Hits()
        func record(_ a: CGPoint, _ b: CGPoint) {
            if abs(a.y - y) <= 1.25 { hits.xs.append(a.x) }
            if abs(b.y - y) <= 1.25 { hits.xs.append(b.x) }
            let dy = b.y - a.y
            guard abs(dy) > 0.0001 else { return }
            let t = (y - a.y) / dy
            if t > 0, t < 1 { hits.xs.append(a.x + (b.x - a.x) * t) }
        }
        func flatten(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint?) {
            var previous = p0
            let steps = 12
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                let u = 1 - t
                let point: CGPoint
                if let p3 {
                    point = CGPoint(
                        x: u * u * u * p0.x + 3 * u * u * t * p1.x + 3 * u * t * t * p2.x + t * t * t * p3.x,
                        y: u * u * u * p0.y + 3 * u * u * t * p1.y + 3 * u * t * t * p2.y + t * t * t * p3.y
                    )
                } else {
                    point = CGPoint(
                        x: u * u * p0.x + 2 * u * t * p1.x + t * t * p2.x,
                        y: u * u * p0.y + 2 * u * t * p1.y + t * t * p2.y
                    )
                }
                record(previous, point)
                previous = point
            }
        }
        path.applyWithBlock { element in
            let item = element.pointee
            switch item.type {
            case .moveToPoint:
                hits.start = item.points[0]
                hits.current = item.points[0]
            case .addLineToPoint:
                record(hits.current, item.points[0])
                hits.current = item.points[0]
            case .addQuadCurveToPoint:
                flatten(hits.current, item.points[0], item.points[1], nil)
                hits.current = item.points[1]
            case .addCurveToPoint:
                flatten(hits.current, item.points[0], item.points[1], item.points[2])
                hits.current = item.points[2]
            case .closeSubpath:
                record(hits.current, hits.start)
                hits.current = hits.start
            @unknown default:
                break
            }
        }
        guard let low = hits.xs.min(), let high = hits.xs.max() else { return 0 }
        return high - low
    }
}
