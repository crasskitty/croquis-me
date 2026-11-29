import CoreGraphics
import Foundation

enum BrushImportError: LocalizedError {
    case unsupported(String)
    case empty(String)

    var errorDescription: String? {
        switch self {
        case .unsupported(let detail): return detail
        case .empty(let name): return "No brushes were found in \(name)."
        }
    }
}

struct BrushImportResult {
    var brushes: [Brush]
    var notes: [String]
}

/// Reads brushes from files: Procreate .brush / .brushset, the app's .croquisbrush JSON, and PNG/JPEG tips.
enum BrushImporter {
    static let supportedExtensions = ["brush", "brushset", Brush.fileExtension, "json", "png", "jpg", "jpeg", "abr"]

    static func importFile(data: Data, filename: String) throws -> BrushImportResult {
        let ext = (filename as NSString).pathExtension.lowercased()
        let base = ((filename as NSString).lastPathComponent as NSString).deletingPathExtension
        switch ext {
        case "brush":
            let zip = try ZipArchive(data: data)
            var brush = try ProcreateBrushReader.brush(in: zip, folder: "", fallbackName: base)
            brush.sanitize()
            return BrushImportResult(brushes: [brush], notes: ProcreateBrushReader.notes(for: brush))
        case "brushset":
            let zip = try ZipArchive(data: data)
            let archives = zip.entries(withFileName: "Brush.archive")
            var brushes: [Brush] = []
            var notes: [String] = []
            for archive in archives {
                let folder = (archive.path as NSString).deletingLastPathComponent
                if var brush = try? ProcreateBrushReader.brush(in: zip, folder: folder, fallbackName: base) {
                    brush.category = base
                    brush.sanitize()
                    brushes.append(brush)
                }
            }
            if brushes.isEmpty { throw BrushImportError.empty(filename) }
            if brushes.count < archives.count { notes.append("\(archives.count - brushes.count) brush(es) in the set could not be read.") }
            return BrushImportResult(brushes: brushes, notes: notes)
        case Brush.fileExtension, "json":
            return BrushImportResult(brushes: try Brush.importJSON(data).map { var b = $0; b.sanitize(); return b }, notes: [])
        case "png", "jpg", "jpeg":
            guard let image = BrushShapes.cgImage(fromPNG: data), let tip = BrushShapes.normalizedTipPNG(from: image) else {
                throw BrushImportError.unsupported("That image could not be read.")
            }
            var brush = Brush(name: base, category: "Imported", source: "Image tip")
            brush.shapePNG = tip
            brush.size = 40
            brush.spacing = 0.15
            brush.pressureSize = 0.5
            return BrushImportResult(brushes: [brush], notes: ["Made a stamp brush from the picture. Dark marks on a light background, or the opaque parts of a transparent PNG, become ink."])
        case "abr":
            throw BrushImportError.unsupported("Photoshop .abr brushes are not supported yet. Export the brush tip from Photoshop as a PNG and import that instead.")
        default:
            throw BrushImportError.unsupported("My Croquis Catalog can import .brush, .brushset, .croquisbrush and PNG/JPEG tips.")
        }
    }
}

/// Procreate brushes: a ZIP with Brush.archive (an NSKeyedArchiver plist whose root object is a SilicaBrush),
/// Shape.png and Grain.png (white = ink). Settings are mostly normalized 0...1.
enum ProcreateBrushReader {
    static func brush(in zip: ZipArchive, folder: String, fallbackName: String) throws -> Brush {
        func path(_ name: String) -> String { folder.isEmpty ? name : "\(folder)/\(name)" }
        guard let archiveData = try zip.contents(of: path("Brush.archive")) else {
            throw BrushImportError.unsupported("This .brush file has no Brush.archive inside.")
        }
        let settings = SilicaSettings(archive: archiveData)
        var brush = Brush(name: settings.string("name") ?? fallbackName, category: "Procreate", source: "Procreate")

        if let shape = try zip.contents(of: path("Shape.png")), let image = BrushShapes.cgImage(fromPNG: shape) {
            let invert = settings.bool("shapeInverted") ?? false
            brush.shapePNG = BrushShapes.normalizedTipPNG(from: image, invertLuminance: invert)
        } else {
            brush.hardness = 0.8
        }
        if let grain = try zip.contents(of: path("Grain.png")), let image = BrushShapes.cgImage(fromPNG: grain) {
            let invert = settings.bool("textureInverted") ?? false
            brush.grainPNG = BrushShapes.normalizedTipPNG(from: image, maxEdge: 512, invertLuminance: invert)
        }
        apply(settings, to: &brush)
        return brush
    }

    /// Maps Procreate settings onto the engine. Unknown or missing values keep the defaults.
    static func apply(_ s: SilicaSettings, to brush: inout Brush) {
        // Procreate sizes are 0...1 of its maximum; treat 1.0 as about 250 canvas pixels.
        if let maxSize = s.number("maxSize") { brush.maxSize = max(4, maxSize * 500) }
        if let paintSize = s.number("paintSize") { brush.size = max(1, paintSize * 250) }
        if let minSize = s.number("minSize"), let maxSize = s.number("maxSize"), maxSize > 0 { brush.minSizeFraction = minSize / maxSize }
        if let opacity = s.number("paintOpacity") ?? s.number("maxOpacity") { brush.opacity = opacity }
        if let spacing = s.number("plotSpacing") { brush.spacing = max(0.02, spacing * 1.2) }
        if let streamline = s.number("plotSmoothing") ?? s.number("plotStreamline") { brush.streamline = streamline }
        if let jitter = s.number("plotJitter") { brush.scatter = jitter * 2 }
        if let pressureSize = s.number("dynamicsPressureSize") { brush.pressureSize = pressureSize }
        if let pressureOpacity = s.number("dynamicsPressureOpacity") { brush.pressureOpacity = pressureOpacity }
        if let tiltSize = s.number("dynamicsTiltSize") { brush.tiltSize = tiltSize }
        if let tiltOpacity = s.number("dynamicsTiltOpacity") { brush.tiltOpacity = tiltOpacity }
        if let speedSize = s.number("dynamicsSpeedSize") { brush.velocitySize = speedSize }
        if let speedOpacity = s.number("dynamicsSpeedOpacity") { brush.velocityOpacity = speedOpacity }
        if let jitterSize = s.number("dynamicsJitterSize") { brush.jitterSize = jitterSize }
        if let jitterOpacity = s.number("dynamicsJitterOpacity") { brush.jitterOpacity = jitterOpacity }
        if let glazed = s.number("dynamicsGlazedFlow") { brush.flow = max(0.02, glazed) }
        if let mix = s.number("dynamicsMix") ?? s.number("dynamicsWetAccumulation") { brush.wetMix = mix }
        if let rotation = s.number("shapeRotation") { brush.angle = rotation * 180 }
        if let scatter = s.number("shapeScatter") { brush.jitterAngle = scatter }
        if let roundness = s.number("shapeRoundness") { brush.roundness = max(0.05, roundness) }
        if s.bool("shapeAzimuth") == true { brush.rotationMode = .azimuth }
        else if s.bool("shapeRandomise") == true { brush.rotationMode = .random }
        else if let orientation = s.number("shapeOrientation"), orientation >= 1 { brush.rotationMode = .followStroke }
        if let textureScale = s.number("textureScale") { brush.grainScale = max(0.1, textureScale * 2) }
        if let depth = s.number("textureDepth") { brush.grainDepth = depth }
        if let movement = s.number("textureMovement") { brush.grainMovesWithStroke = movement > 0.5 }
        // Taper lengths are 0...1 of a long stroke.
        if let start = s.number("pencilTaperStartLength") ?? s.number("taperStartLength") { brush.taperStart = start * 300 }
        if let end = s.number("pencilTaperEndLength") ?? s.number("taperEndLength") { brush.taperEnd = end * 300 }
        if let taperSize = s.number("taperSize") { brush.taperMinFraction = max(0.02, 1 - taperSize) }
    }

    static func notes(for brush: Brush) -> [String] {
        var notes: [String] = []
        if brush.shapePNG == nil { notes.append("This brush uses one of Procreate's built-in shapes, which is not inside the file, so a round tip stands in.") }
        if brush.wetMix > 0 { notes.append("Wet mixing was imported but is not painted yet.") }
        return notes
    }
}

/// Reads a SilicaBrush keyed archive as a plain property list. Scalar settings sit directly in the root object;
/// strings (the name) are UID references into `$objects`. No classes are instantiated, so a hostile file cannot run code.
struct SilicaSettings {
    private var values: [String: Any] = [:]

    init(archive: Data) {
        values = Self.read(archive) ?? [:]
    }

    init(values: [String: Any]) { self.values = values }

    func number(_ key: String) -> Double? {
        if let n = values[key] as? NSNumber { return n.doubleValue }
        return nil
    }

    func bool(_ key: String) -> Bool? {
        (values[key] as? NSNumber)?.boolValue
    }

    func string(_ key: String) -> String? {
        guard let s = values[key] as? String, s != "$null", !s.isEmpty else { return nil }
        return s
    }

    var keys: [String] { Array(values.keys) }

    /// NSKeyedArchiver UIDs come back from PropertyListSerialization as opaque objects whose description ends in "{value = N}".
    static func uidIndex(_ value: Any) -> Int? {
        if let dictionary = value as? [String: Any], let index = dictionary["CF$UID"] as? Int { return index }
        let text = String(describing: value)
        guard text.contains("CFKeyedArchiverUID") || text.contains("UID"), let range = text.range(of: "value = ") else { return nil }
        let digits = text[range.upperBound...].prefix { $0.isNumber }
        return Int(digits)
    }

    static func read(_ data: Data) -> [String: Any]? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let objects = plist["$objects"] as? [Any], objects.count > 1 else { return nil }
        var rootIndex = 1
        if let top = plist["$top"] as? [String: Any], let rootRef = top["root"], let index = uidIndex(rootRef), index < objects.count {
            rootIndex = index
        }
        guard let root = objects[rootIndex] as? [String: Any] else { return nil }
        var values: [String: Any] = [:]
        for (key, value) in root where key != "$class" {
            if value is NSNumber || value is String {
                values[key] = value
            } else if let index = uidIndex(value), index > 0, index < objects.count, let string = objects[index] as? String {
                values[key] = string
            }
        }
        return values
    }
}
