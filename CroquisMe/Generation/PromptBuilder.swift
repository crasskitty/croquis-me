import Foundation

enum IllustrationStyle: String, Codable, CaseIterable, Identifiable {
    case markerSketch, watercolor, cleanLineArt, pencil, raveEditorial

    var id: String { rawValue }

    var label: String {
        switch self {
        case .markerSketch: return "Marker sketch"
        case .watercolor: return "Watercolor"
        case .cleanLineArt: return "Clean line art"
        case .pencil: return "Pencil study"
        case .raveEditorial: return "Rave editorial"
        }
    }

    var phrase: String {
        switch self {
        case .markerSketch: return "fashion design illustration, alcohol marker and fineliner, loose confident lines, soft skin shading"
        case .watercolor: return "fashion illustration in watercolor and ink, soft washes, elegant line"
        case .cleanLineArt: return "clean black ink line art, fashion croquis template, even line weight, no shading"
        case .pencil: return "graphite pencil fashion figure drawing, soft tonal shading, sketchbook paper"
        case .raveEditorial: return "rave fashion editorial illustration, neon gel lighting, glossy highlights, high contrast, festival energy"
        }
    }
}

enum FigureCoverage: String, Codable, CaseIterable, Identifiable {
    case bodysuit, underwear, unclothed

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bodysuit: return "Plain bodysuit"
        case .underwear: return "Simple underwear"
        case .unclothed: return "Unclothed figure study"
        }
    }

    var phrase: String {
        switch self {
        case .bodysuit: return "wearing a plain seamless skin-tone bodysuit"
        case .underwear: return "wearing simple plain seamless underwear"
        case .unclothed: return "unclothed artistic figure study, non-sexual, anatomical reference"
        }
    }
}

enum PromptBuilder {
    static func bodyShapePhrase(_ p: BodyProportions) -> String {
        let bust = p[.bustWidth], waist = p[.waistWidth], hip = p[.hipWidth], shoulder = p[.shoulderWidth]
        let waistRatio = waist / max(hip, bust)
        if hip > bust * 1.06 && hip > shoulder * 0.9 { return waistRatio < 0.78 ? "pear-shaped figure with a defined waist and fuller hips" : "pear-shaped figure with fuller hips" }
        if shoulder > hip * 1.25 && bust > hip { return "inverted-triangle figure with broader shoulders" }
        if waistRatio < 0.75 { return "hourglass figure with a defined waist" }
        if waist >= bust * 0.95 { return "apple-shaped figure with a fuller middle" }
        return "straight, balanced figure"
    }

    static func positive(view: FigureView, pose: FigurePose, mode: FigureMode, proportions: BodyProportions, style: IllustrationStyle, coverage: FigureCoverage, subject: String, extra: String) -> String {
        let cleaned = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        // Always describe an adult figure.
        let who = cleaned.lowercased().contains("adult") ? cleaned : "adult \(cleaned.isEmpty ? "person" : cleaned)"
        var parts = [
            "full-body fashion croquis of an \(who)",
            view == .front ? "front view, facing the viewer" : "back view, seen from behind, back of the head",
            pose == .standing ? "standing straight, arms relaxed slightly away from the body" : "classic fashion walking pose with a hip shift, weight on one leg",
            mode == .fashion ? "elongated nine-heads fashion proportions" : "realistic true-to-life proportions",
            bodyShapePhrase(proportions),
            coverage.phrase,
            style.phrase,
            "plain white background, centered, entire figure visible head to toe"
        ]
        let trimmed = extra.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { parts.append(trimmed) }
        return parts.joined(separator: ", ")
    }

    static let negative = "child, minor, cropped, out of frame, extra limbs, extra fingers, deformed hands, distorted proportions, text, watermark, logo, busy background, multiple people"
}
