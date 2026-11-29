import Foundation

enum BrushRotationMode: String, Codable, CaseIterable, Identifiable {
    case fixed, followStroke, azimuth, random
    var id: String { rawValue }
    var label: String {
        switch self {
        case .fixed: return "Fixed"
        case .followStroke: return "Follow stroke"
        case .azimuth: return "Pencil azimuth"
        case .random: return "Random"
        }
    }
}

/// A stamp brush. This struct is also the app's shareable brush format (`.croquisbrush`, JSON),
/// with the shape and grain images embedded as base64 PNG.
struct Brush: Codable, Identifiable, Equatable {
    var formatVersion = 1
    var id = UUID()
    var name: String
    var category: String = "Imported"
    var source: String = "My Croquis Catalog"

    /// Grayscale PNG, white = ink. Nil means a round tip made from `hardness`.
    var shapePNG: Data?
    /// Grayscale PNG, white = ink, tiled across the canvas. Nil means no grain.
    var grainPNG: Data?
    var hardness: Double = 0.9

    // Size, in canvas pixels.
    var size: Double = 12
    var minSizeFraction: Double = 0.05
    var maxSize: Double = 400

    // Opacity: `opacity` caps the whole stroke; `flow` is per stamp.
    var opacity: Double = 1
    var flow: Double = 1

    var spacing: Double = 0.1 // fraction of the stamp size
    var streamline: Double = 0.3 // 0...1
    var taperStart: Double = 0 // canvas pixels
    var taperEnd: Double = 0
    var taperMinFraction: Double = 0.1

    // Apple Pencil dynamics. Negative values invert the response, like Procreate.
    var pressureSize: Double = 0.8
    var pressureOpacity: Double = 0
    var pressureGamma: Double = 1.0 // pressure curve: p^gamma
    var tiltSize: Double = 0
    var tiltOpacity: Double = 0
    var velocitySize: Double = 0
    var velocityOpacity: Double = 0

    // Jitter.
    var jitterSize: Double = 0
    var jitterOpacity: Double = 0
    var jitterAngle: Double = 0 // 0...1 of a full turn
    var scatter: Double = 0 // fraction of size

    var rotationMode: BrushRotationMode = .fixed
    var angle: Double = 0 // degrees
    var roundness: Double = 1 // 1 = as drawn, 0.2 = squashed (chisel)

    var grainScale: Double = 1
    var grainDepth: Double = 0.6
    var grainMovesWithStroke = false

    /// Wet mix: how much the brush picks up color under it. Stored and imported; the engine does not use it yet.
    var wetMix: Double = 0

    var isEraserDefault = false

    static let fileExtension = "croquisbrush"

    func exportJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    static func importJSON(_ data: Data) throws -> [Brush] {
        let decoder = JSONDecoder()
        if let many = try? decoder.decode([Brush].self, from: data) { return many.map { $0.withNewID() } }
        return [try decoder.decode(Brush.self, from: data).withNewID()]
    }

    func withNewID() -> Brush {
        var copy = self
        copy.id = UUID()
        return copy
    }

    /// Clamp every field into the range the engine handles, after an import.
    mutating func sanitize() {
        func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { v.isFinite ? min(max(v, lo), hi) : lo }
        size = clamp(size, 0.5, maxSize)
        minSizeFraction = clamp(minSizeFraction, 0, 1)
        opacity = clamp(opacity, 0, 1)
        flow = clamp(flow, 0.005, 1)
        spacing = clamp(spacing, 0.01, 5)
        streamline = clamp(streamline, 0, 1)
        taperStart = clamp(taperStart, 0, 2000)
        taperEnd = clamp(taperEnd, 0, 2000)
        pressureSize = clamp(pressureSize, -1, 1)
        pressureOpacity = clamp(pressureOpacity, -1, 1)
        pressureGamma = clamp(pressureGamma, 0.2, 5)
        tiltSize = clamp(tiltSize, -1, 1)
        tiltOpacity = clamp(tiltOpacity, -1, 1)
        velocitySize = clamp(velocitySize, -1, 1)
        velocityOpacity = clamp(velocityOpacity, -1, 1)
        jitterSize = clamp(jitterSize, 0, 1)
        jitterOpacity = clamp(jitterOpacity, 0, 1)
        jitterAngle = clamp(jitterAngle, 0, 1)
        scatter = clamp(scatter, 0, 5)
        roundness = clamp(roundness, 0.05, 1)
        grainScale = clamp(grainScale, 0.05, 20)
        grainDepth = clamp(grainDepth, 0, 1)
        wetMix = clamp(wetMix, 0, 1)
        hardness = clamp(hardness, 0, 1)
    }
}

enum BrushPresets {
    static let all: [Brush] = [hardRound, pencil, technicalPen, fineliner, marker, gouache, airbrush, chalk, knitStamp, eraser]

    /// Opaque circle. Distinct from the thin technical pen: this is the plain hard round.
    static var hardRound: Brush {
        var b = Brush(name: "Hard Round", category: "Inking", source: "Built in")
        b.hardness = 1
        b.size = 16
        b.spacing = 0.04
        b.flow = 1
        b.opacity = 1
        b.pressureSize = 0.25
        b.minSizeFraction = 0.45
        b.streamline = 0.35
        return b
    }

    static var pencil: Brush {
        var b = Brush(name: "Sketch Pencil", category: "Sketching", source: "Built in")
        b.shapePNG = BrushShapes.roundTipPNG(hardness: 0.55)
        b.grainPNG = BrushShapes.paperGrainPNG(seed: 7)
        b.size = 5; b.spacing = 0.08; b.flow = 0.55; b.opacity = 0.9
        b.pressureSize = 0.35; b.pressureOpacity = 0.85; b.pressureGamma = 1.3
        b.tiltSize = 0.9; b.tiltOpacity = -0.3; b.grainDepth = 0.75; b.grainScale = 0.6
        b.streamline = 0.15; b.jitterAngle = 1; b.rotationMode = .random
        return b
    }

    static var technicalPen: Brush {
        var b = Brush(name: "Technical Pen", category: "Inking", source: "Built in")
        b.hardness = 1; b.size = 3; b.spacing = 0.05; b.flow = 1; b.opacity = 1
        b.pressureSize = 0.1; b.streamline = 0.55; b.minSizeFraction = 0.5
        return b
    }

    static var fineliner: Brush {
        var b = Brush(name: "Fineliner", category: "Inking", source: "Built in")
        b.hardness = 0.95; b.size = 4; b.spacing = 0.05; b.pressureSize = 0.55; b.pressureGamma = 0.8
        b.streamline = 0.4; b.taperStart = 18; b.taperEnd = 26; b.taperMinFraction = 0.15
        return b
    }

    static var marker: Brush {
        var b = Brush(name: "Chisel Marker", category: "Color", source: "Built in")
        b.hardness = 0.85; b.size = 26; b.spacing = 0.04; b.flow = 0.18; b.opacity = 0.65
        b.pressureSize = 0.1; b.rotationMode = .fixed; b.angle = 35; b.roundness = 0.32
        b.streamline = 0.25
        return b
    }

    static var gouache: Brush {
        var b = Brush(name: "Gouache", category: "Painting", source: "Built in")
        b.shapePNG = BrushShapes.bristleTipPNG(seed: 3)
        b.grainPNG = BrushShapes.canvasGrainPNG()
        b.size = 34; b.spacing = 0.06; b.flow = 0.45; b.opacity = 1
        b.pressureSize = 0.5; b.pressureOpacity = 0.4; b.rotationMode = .followStroke
        b.grainDepth = 0.35; b.wetMix = 0.4; b.taperEnd = 30
        return b
    }

    static var airbrush: Brush {
        var b = Brush(name: "Soft Airbrush", category: "Painting", source: "Built in")
        b.hardness = 0; b.size = 90; b.spacing = 0.06; b.flow = 0.05; b.opacity = 0.8
        b.pressureSize = 0.2; b.pressureOpacity = 0.9; b.streamline = 0.1
        return b
    }

    static var chalk: Brush {
        var b = Brush(name: "Chalk", category: "Sketching", source: "Built in")
        b.shapePNG = BrushShapes.chalkTipPNG(seed: 11)
        b.grainPNG = BrushShapes.paperGrainPNG(seed: 19)
        b.size = 22; b.spacing = 0.12; b.flow = 0.7; b.pressureSize = 0.4; b.pressureOpacity = 0.6
        b.jitterAngle = 1; b.rotationMode = .random; b.grainDepth = 0.85; b.grainScale = 1.2
        b.tiltSize = 0.6
        return b
    }

    static var knitStamp: Brush {
        var b = Brush(name: "Knit Texture Stamp", category: "Textures", source: "Built in")
        b.shapePNG = BrushShapes.knitTipPNG()
        b.size = 60; b.spacing = 0.9; b.flow = 0.9; b.pressureSize = 0.2; b.pressureOpacity = 0.3
        b.rotationMode = .followStroke; b.streamline = 0.5
        return b
    }

    static var eraser: Brush {
        var b = Brush(name: "Eraser", category: "Erasers", source: "Built in")
        b.hardness = 0.7; b.size = 30; b.spacing = 0.06; b.pressureSize = 0.3; b.isEraserDefault = true
        return b
    }
}
