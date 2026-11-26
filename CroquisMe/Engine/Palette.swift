import Foundation

/// A color in hue, saturation, brightness (all 0...1) plus alpha.
struct HSBColor: Codable, Equatable, Hashable {
    var hue: Double
    var saturation: Double
    var brightness: Double
    var alpha: Double = 1

    static let black = HSBColor(hue: 0, saturation: 0, brightness: 0)
    static let white = HSBColor(hue: 0, saturation: 0, brightness: 1)

    var rgb: (r: Double, g: Double, b: Double) {
        let h = (hue.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1) * 6
        let c = brightness * saturation
        let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
        let m = brightness - c
        let (r, g, b): (Double, Double, Double)
        switch Int(h) {
        case 0: (r, g, b) = (c, x, 0)
        case 1: (r, g, b) = (x, c, 0)
        case 2: (r, g, b) = (0, c, x)
        case 3: (r, g, b) = (0, x, c)
        case 4: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        return (r + m, g + m, b + m)
    }

    init(hue: Double, saturation: Double, brightness: Double, alpha: Double = 1) {
        self.hue = hue; self.saturation = saturation; self.brightness = brightness; self.alpha = alpha
    }

    init(r: Double, g: Double, b: Double, alpha: Double = 1) {
        let maxV = max(r, g, b), minV = min(r, g, b), delta = maxV - minV
        var h = 0.0
        if delta > 0 {
            if maxV == r { h = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
            else if maxV == g { h = (b - r) / delta + 2 }
            else { h = (r - g) / delta + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        self.init(hue: h, saturation: maxV == 0 ? 0 : delta / maxV, brightness: maxV, alpha: alpha)
    }

    init?(hex: String) {
        guard let rgba = RGBA(hex: hex) else { return nil }
        self.init(r: Double(rgba.r), g: Double(rgba.g), b: Double(rgba.b))
    }

    var hex: String {
        let c = rgb
        return String(format: "#%02X%02X%02X", Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded()))
    }
}

struct Palette: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var colors: [HSBColor]

    static let fashionBasics = Palette(name: "Studio basics", colors: [
        "#1E1A18", "#5B4A42", "#9C8E86", "#F4EEE6", "#B5523B", "#D98E73", "#2F4B3A", "#7E9C82",
        "#1F3A5F", "#7FA6C9", "#E7C873", "#C7A2C9"
    ].compactMap { HSBColor(hex: $0) })

    static let rave = Palette(name: "Rave neons", colors: [
        "#FF2BD6", "#00F0FF", "#B6FF00", "#FFE600", "#FF6B00", "#7A00FF", "#00FF85", "#FF0055",
        "#C0C0C8", "#111111", "#FFFFFF", "#3D00B8"
    ].compactMap { HSBColor(hex: $0) })
}

/// Procreate .swatches: a ZIP holding Swatches.json, an array of palettes,
/// each with "name" and "swatches" (hue, saturation, brightness, alpha; null for empty slots).
enum SwatchesImporter {
    static func palettes(from data: Data, fallbackName: String) throws -> [Palette] {
        let zip = try ZipArchive(data: data)
        guard let entry = zip.entries(withFileName: "Swatches.json").first else {
            throw BrushImportError.unsupported("This .swatches file has no Swatches.json inside.")
        }
        let json = try JSONSerialization.jsonObject(with: try zip.contents(of: entry))
        let list: [[String: Any]] = (json as? [[String: Any]]) ?? ((json as? [String: Any]).map { [$0] } ?? [])
        var palettes: [Palette] = []
        for item in list {
            let swatches = item["swatches"] as? [Any] ?? []
            let colors: [HSBColor] = swatches.compactMap { entry in
                guard let s = entry as? [String: Any] else { return nil }
                func n(_ key: String) -> Double? { (s[key] as? NSNumber)?.doubleValue }
                guard let h = n("hue"), let sat = n("saturation"), let b = n("brightness") else { return nil }
                return HSBColor(hue: h, saturation: sat, brightness: b, alpha: n("alpha") ?? 1)
            }
            if !colors.isEmpty { palettes.append(Palette(name: item["name"] as? String ?? fallbackName, colors: colors)) }
        }
        if palettes.isEmpty { throw BrushImportError.empty(fallbackName) }
        return palettes
    }
}
