import CoreGraphics
import Foundation

struct SkinTone: Identifiable, Equatable, Codable {
    var id: String { hex }
    var name: String
    var hex: String

    static let palette: [SkinTone] = [
        SkinTone(name: "Porcelain", hex: "#F6E3D6"),
        SkinTone(name: "Ivory", hex: "#EFD3BC"),
        SkinTone(name: "Sand", hex: "#E0B994"),
        SkinTone(name: "Honey", hex: "#C99567"),
        SkinTone(name: "Caramel", hex: "#A8714A"),
        SkinTone(name: "Chestnut", hex: "#7F5136"),
        SkinTone(name: "Espresso", hex: "#5A3825"),
        SkinTone(name: "Ebony", hex: "#3D2619"),
        SkinTone(name: "Pale grey", hex: "#E6E6E6")
    ]
}

/// How the figure looks. Stored on each croquis.
struct CroquisStyle: Codable, Equatable {
    var lineWeight: Double = 2.0
    var outlineOnly: Bool = false
    var skinHex: String = "#E0B994"
    var showGuides: Bool = true
    var lineHex: String = "#2B2522"

    static let template = CroquisStyle(lineWeight: 1.4, outlineOnly: true, skinHex: "#FFFFFF", showGuides: true, lineHex: "#8A8580")
}

struct RGBA: Equatable {
    var r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat = 1

    init(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        r = CGFloat((value >> 16) & 0xFF) / 255
        g = CGFloat((value >> 8) & 0xFF) / 255
        b = CGFloat(value & 0xFF) / 255
        a = 1
    }

    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
}
