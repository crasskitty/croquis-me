import CoreTransferable
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum ImageTools {
    /// Redraws a photo upright (applying its EXIF orientation) and shrinks it, so Vision and storage see the same pixels.
    static func uprightJPEG(from image: UIImage, maxEdge: CGFloat = 2000, quality: CGFloat = 0.85) -> Data? {
        let longest = max(image.size.width, image.size.height) * image.scale
        guard longest > 0 else { return nil }
        let ratio = longest > maxEdge ? maxEdge / longest : 1
        let target = CGSize(width: floor(image.size.width * image.scale * ratio), height: floor(image.size.height * image.scale * ratio))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return rendered.jpegData(compressionQuality: quality)
    }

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

struct ImportedPhoto: Transferable {
    var data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { data in ImportedPhoto(data: data) }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    var onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        context.coordinator.onCapture = onCapture
        context.coordinator.dismiss = dismiss
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {
        context.coordinator.onCapture = onCapture
        context.coordinator.dismiss = dismiss
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var onCapture: ((UIImage) -> Void)?
        var dismiss: DismissAction?

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { onCapture?(image) }
            dismiss?()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { dismiss?() }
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
