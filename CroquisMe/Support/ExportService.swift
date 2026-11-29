import UIKit

/// Writes PNG and PDF files to a temporary folder for the share sheet.
enum ExportService {
    static func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func safeName(_ name: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|")).joined(separator: "-")
        return cleaned.isEmpty ? "Croquis" : cleaned
    }

    static func png(_ image: UIImage, name: String) -> URL? {
        let url = folder().appendingPathComponent("\(safeName(name)).png")
        guard let data = image.pngData(), (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    static func data(_ data: Data, name: String, ext: String) -> URL? {
        let url = folder().appendingPathComponent("\(safeName(name)).\(ext)")
        return (try? data.write(to: url, options: .atomic)) != nil ? url : nil
    }

    /// Two images next to each other on white, for front + back.
    static func sideBySide(_ left: UIImage, _ right: UIImage, gap: CGFloat = 40) -> UIImage {
        let height = max(left.size.height, right.size.height)
        let size = CGSize(width: left.size.width + right.size.width + gap * 3, height: height + gap * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(left.scale, right.scale)
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            left.draw(in: CGRect(x: gap, y: gap, width: left.size.width, height: left.size.height))
            right.draw(in: CGRect(x: gap * 2 + left.size.width, y: gap, width: right.size.width, height: right.size.height))
        }
    }

    /// US Letter pages, one image per page, fitted inside margins, with a small caption.
    static func pdf(pages: [(image: UIImage, caption: String)], name: String, landscape: Bool = false) -> URL? {
        let page = landscape ? CGRect(x: 0, y: 0, width: 792, height: 612) : CGRect(x: 0, y: 0, width: 612, height: 792)
        let url = folder().appendingPathComponent("\(safeName(name)).pdf")
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextCreator as String: AppIdentity.displayName, kCGPDFContextTitle as String: name]
        let renderer = UIGraphicsPDFRenderer(bounds: page, format: format)
        do {
            try renderer.writePDF(to: url) { context in
                for item in pages {
                    context.beginPage()
                    let content = page.insetBy(dx: 36, dy: 36).divided(atDistance: 20, from: .maxYEdge)
                    item.image.draw(in: ImageTools.aspectFit(item.image.size, in: content.remainder))
                    let attributes: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 9),
                        .foregroundColor: UIColor.darkGray
                    ]
                    (item.caption as NSString).draw(in: content.slice, withAttributes: attributes)
                }
            }
            return url
        } catch {
            return nil
        }
    }

    /// One line describing the figure, for PDF captions.
    static func caption(for croquis: Croquis, view: FigureView, unit: LengthUnit) -> String {
        let m = croquis.measurements
        var parts = ["\(croquis.name) · \(view.label) · \(croquis.mode.label) · \(croquis.pose.label)"]
        let fields: [BodyMeasurements.Field] = [.height, .bust, .waist, .fullHip]
        let values = fields.compactMap { field -> String? in
            guard let inches = m[field] else { return nil }
            let rendered = field == .height ? unit.formatHeight(inches: inches) : unit.format(inches: inches)
            return "\(field.label) \(rendered)"
        }
        if !values.isEmpty { parts.append(values.joined(separator: ", ")) }
        parts.append("Made with \(AppIdentity.displayName)")
        return parts.joined(separator: "   ·   ")
    }
}
