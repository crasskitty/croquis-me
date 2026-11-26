import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Platform-neutral bitmap helpers (no UIKit), so they also run in the macOS logic check.
enum BitmapExport {
    /// Makes a y-down RGBA context of the given pixel size, runs `draw`, and returns PNG data.
    static func png(size: CGSize, draw: (CGContext, CGRect) -> Void) -> Data? {
        let width = Int(size.width.rounded()), height = Int(size.height.rounded())
        guard width > 0, height > 0,
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        // Bitmap contexts start at the bottom left; flip so y grows downward like UIKit.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        let rect = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        draw(context, rect)
        guard let image = context.makeImage() else { return nil }
        return pngData(image)
    }

    static func pngData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    static func poseMapPNG(_ figure: CroquisFigure, size: CGSize) -> Data? {
        png(size: size) { context, rect in PoseMapRenderer.draw(figure, in: context, rect: rect) }
    }

    static func silhouettePNG(_ figure: CroquisFigure, size: CGSize) -> Data? {
        png(size: size) { context, rect in CroquisRenderer.drawSilhouette(figure, in: context, rect: rect) }
    }
}
