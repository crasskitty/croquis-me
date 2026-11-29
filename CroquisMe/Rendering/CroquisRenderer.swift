import CoreGraphics
import Foundation

/// Draws a figure into any y-down CoreGraphics context: SwiftUI Canvas, UIKit image and PDF renderers
/// all share this code.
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
}
