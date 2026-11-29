import SwiftUI
import UIKit

enum ImageTools {
    /// The croquis reference for the drawing canvas: vector figure or AI image, at canvas pixel size, on transparent.
    static func referenceImage(croquis: Croquis, view: FigureView, useAI: Bool, style: CroquisStyle? = nil,
                               size: CGSize = CGSize(width: StudioDocument.canvasWidth, height: StudioDocument.canvasHeight)) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let rect = CGRect(origin: .zero, size: size)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            drawUnderlay(croquis: croquis, view: view, useAI: useAI, showFigure: true, opacity: 1, style: style, in: context.cgContext, rect: rect)
        }.cgImage
    }

    /// The figure on white, for previews, templates and exports without a design.
    static func figureImage(croquis: Croquis, view: FigureView, style: CroquisStyle? = nil, useAI: Bool = false,
                            size: CGSize = AppIdentity.pageSize, scale: CGFloat = 2) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let rect = CGRect(origin: .zero, size: size)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(rect)
            drawUnderlay(croquis: croquis, view: view, useAI: useAI, showFigure: true, opacity: 1, style: style, in: context.cgContext, rect: rect)
        }
    }

    static func drawUnderlay(croquis: Croquis, view: FigureView, useAI: Bool, showFigure: Bool, opacity: Double, style: CroquisStyle?, in cg: CGContext, rect: CGRect) {
        guard showFigure else { return }
        cg.saveGState()
        cg.setAlpha(CGFloat(opacity))
        if useAI, let data = croquis.aiImage(view), let image = UIImage(data: data) {
            image.draw(in: aspectFit(image.size, in: rect))
        } else {
            CroquisRenderer.draw(croquis.figure(view), style: style ?? croquis.style, in: cg, rect: rect)
        }
        cg.restoreGState()
    }

    static func aspectFit(_ size: CGSize, in rect: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: rect.midX - fitted.width / 2, y: rect.midY - fitted.height / 2, width: fitted.width, height: fitted.height)
    }
}

/// The share sheet, for exported files.
struct ActivityView: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ShareFiles: Identifiable {
    let id = UUID()
    var urls: [URL]
}
