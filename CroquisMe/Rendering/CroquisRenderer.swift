import CoreGraphics
import Foundation

/// Draws a figure into any y-down CoreGraphics context: SwiftUI Canvas, UIKit image and PDF renderers,
/// and the bitmap contexts used for pose maps all share this code.
enum CroquisRenderer {
    /// The transform that fits a figure into `rect`, centered, with a margin.
    static func fitTransform(for figure: CroquisFigure, in rect: CGRect, margin: CGFloat = 0.04) -> CGAffineTransform {
        let bounds = figure.bounds.union(CGRect(x: -1, y: 0, width: 2, height: figure.height))
        let inset = rect.insetBy(dx: rect.width * margin, dy: rect.height * margin)
        let scale = min(inset.width / bounds.width, inset.height / bounds.height)
        let drawnWidth = bounds.width * scale
        let drawnHeight = bounds.height * scale
        let originX = inset.minX + (inset.width - drawnWidth) / 2 - bounds.minX * scale
        let originY = inset.minY + (inset.height - drawnHeight) / 2 - bounds.minY * scale
        return CGAffineTransform(translationX: originX, y: originY).scaledBy(x: scale, y: scale)
    }

    static func draw(_ figure: CroquisFigure, style: CroquisStyle, in context: CGContext, rect: CGRect, transform explicit: CGAffineTransform? = nil) {
        let transform = explicit ?? fitTransform(for: figure, in: rect)
        let scale = transform.a
        context.saveGState()
        context.concatenate(transform)
        let lineColor = (RGBA(hex: style.lineHex) ?? RGBA(r: 0.17, g: 0.15, b: 0.13)).cgColor
        let fill = style.outlineOnly ? nil : RGBA(hex: style.skinHex)?.cgColor
        let lineWidth = CGFloat(style.lineWeight) / max(scale, 0.0001)
        context.setLineJoin(.round)
        context.setLineCap(.round)

        func paint(_ path: CGPath) {
            if let fill {
                context.addPath(path)
                context.setFillColor(fill)
                context.fillPath()
            } else {
                // Outline only: a white fill so arms cover the body lines behind them.
                context.addPath(path)
                context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
                context.fillPath()
            }
            context.addPath(path)
            context.setStrokeColor(lineColor)
            context.setLineWidth(lineWidth)
            context.strokePath()
        }

        paint(figure.body)

        if style.showGuides {
            context.saveGState()
            context.addPath(figure.body)
            context.clip()
            for guide in figure.guides {
                context.addPath(guide.path)
                switch guide.kind {
                case .apex:
                    context.setFillColor(lineColor.copy(alpha: 0.6) ?? lineColor)
                    context.fillPath()
                    continue
                case .centerLine:
                    context.setLineDash(phase: 0, lengths: [6 / scale, 4 / scale])
                    context.setStrokeColor(lineColor.copy(alpha: 0.45) ?? lineColor)
                case .levelLine:
                    context.setLineDash(phase: 0, lengths: [2 / scale, 3 / scale])
                    context.setStrokeColor(lineColor.copy(alpha: 0.35) ?? lineColor)
                case .princessLine, .faceGuide:
                    context.setLineDash(phase: 0, lengths: [])
                    context.setStrokeColor(lineColor.copy(alpha: 0.28) ?? lineColor)
                case .backDetail:
                    context.setLineDash(phase: 0, lengths: [])
                    context.setStrokeColor(lineColor.copy(alpha: 0.5) ?? lineColor)
                }
                context.setLineWidth(max(lineWidth * 0.5, 0.6 / scale))
                context.strokePath()
            }
            context.setLineDash(phase: 0, lengths: [])
            context.restoreGState()
        }

        for arm in figure.arms { paint(arm) }
        context.restoreGState()
    }

    /// Solid black-on-white silhouette, used as a control or init image for AI rendering.
    static func drawSilhouette(_ figure: CroquisFigure, in context: CGContext, rect: CGRect) {
        let transform = fitTransform(for: figure, in: rect)
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rect)
        context.saveGState()
        context.concatenate(transform)
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.addPath(figure.body)
        context.fillPath()
        for arm in figure.arms {
            context.addPath(arm)
            context.fillPath()
        }
        context.restoreGState()
    }
}

/// OpenPose-style skeleton images that ControlNet OpenPose models expect.
enum PoseMapRenderer {
    /// Limb pairs and colors from the reference OpenPose drawing code (COCO-18, zero-based).
    static let limbs: [(PoseKeypoint, PoseKeypoint)] = [
        (.neck, .rightShoulder), (.neck, .leftShoulder), (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist), (.neck, .rightHip), (.rightHip, .rightKnee),
        (.rightKnee, .rightAnkle), (.neck, .leftHip), (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
        (.neck, .nose), (.nose, .rightEye), (.rightEye, .rightEar), (.nose, .leftEye), (.leftEye, .leftEar)
    ]

    static let colors: [(CGFloat, CGFloat, CGFloat)] = [
        (255, 0, 0), (255, 85, 0), (255, 170, 0), (255, 255, 0), (170, 255, 0), (85, 255, 0), (0, 255, 0),
        (0, 255, 85), (0, 255, 170), (0, 255, 255), (0, 170, 255), (0, 85, 255), (0, 0, 255), (85, 0, 255),
        (170, 0, 255), (255, 0, 255), (255, 0, 170), (255, 0, 85)
    ]

    static func draw(_ figure: CroquisFigure, in context: CGContext, rect: CGRect) {
        let transform = CroquisRenderer.fitTransform(for: figure, in: rect)
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(rect)
        let points = figure.keypoints.mapValues { $0.applying(transform) }
        let stick = max(4, rect.height / 160)
        context.setLineCap(.round)
        for (index, limb) in limbs.enumerated() {
            guard let a = points[limb.0], let b = points[limb.1] else { continue }
            let color = colors[index]
            context.setStrokeColor(CGColor(srgbRed: color.0 / 255, green: color.1 / 255, blue: color.2 / 255, alpha: 0.6))
            context.setLineWidth(stick * 2)
            context.move(to: a)
            context.addLine(to: b)
            context.strokePath()
        }
        for keypoint in PoseKeypoint.allCases {
            guard let point = points[keypoint] else { continue }
            let color = colors[keypoint.rawValue]
            context.setFillColor(CGColor(srgbRed: color.0 / 255, green: color.1 / 255, blue: color.2 / 255, alpha: 1))
            context.fillEllipse(in: CGRect(x: point.x - stick, y: point.y - stick, width: stick * 2, height: stick * 2))
        }
    }

    /// OpenPose JSON (the format ComfyUI and A1111 pose editors read), in pixel coordinates of `size`.
    static func openPoseJSON(_ figure: CroquisFigure, size: CGSize) -> [String: Any] {
        let transform = CroquisRenderer.fitTransform(for: figure, in: CGRect(origin: .zero, size: size))
        var flat: [Double] = []
        for keypoint in PoseKeypoint.allCases {
            if let point = figure.keypoints[keypoint]?.applying(transform) {
                flat += [Double(point.x), Double(point.y), 1]
            } else {
                flat += [0, 0, 0]
            }
        }
        return [
            "canvas_width": Int(size.width),
            "canvas_height": Int(size.height),
            "people": [["pose_keypoints_2d": flat]]
        ]
    }
}
