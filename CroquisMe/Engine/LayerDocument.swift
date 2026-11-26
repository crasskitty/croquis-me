import Foundation

enum LayerBlendMode: Int, Codable, CaseIterable, Identifiable {
    case normal = 0, multiply, screen, overlay, darken, lighten, add

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .normal: return "Normal"
        case .multiply: return "Multiply"
        case .screen: return "Screen"
        case .overlay: return "Overlay"
        case .darken: return "Darken"
        case .lighten: return "Lighten"
        case .add: return "Add"
        }
    }
}

struct LayerInfo: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var isVisible = true
    var isLocked = false
    var alphaLocked = false
    var opacity: Double = 1
    var blendMode: LayerBlendMode = .normal
}

/// One view's stack. The croquis reference sits under every layer and is always locked.
struct LayerStack: Codable, Equatable {
    /// Bottom to top.
    var layers: [LayerInfo]
    var activeLayerID: UUID?
    var showReference = true
    var referenceOpacity: Double = 0.85
    var referenceUsesAI = false

    static func starter() -> LayerStack {
        let sketch = LayerInfo(name: "Sketch")
        let color = LayerInfo(name: "Color", blendMode: .multiply)
        let lines = LayerInfo(name: "Line art")
        return LayerStack(layers: [color, sketch, lines], activeLayerID: lines.id)
    }

    var activeIndex: Int? { layers.firstIndex { $0.id == activeLayerID } }
    var activeLayer: LayerInfo? { activeIndex.map { layers[$0] } }

    func index(of id: UUID) -> Int? { layers.firstIndex { $0.id == id } }
}

/// The saved file: a ZIP with manifest.json and one PNG per layer, per view.
/// Saved in the database for each design and exportable as a `.croquisme` file.
struct StudioDocument {
    static let fileExtension = "croquisme"
    static let canvasWidth = 1536
    static let canvasHeight = 2048

    struct Manifest: Codable {
        var formatVersion = 1
        var app = "Croquis Me"
        var canvasWidth = StudioDocument.canvasWidth
        var canvasHeight = StudioDocument.canvasHeight
        var front: LayerStack
        var back: LayerStack
    }

    var manifest: Manifest
    /// Keyed by "front/<uuid>" or "back/<uuid>"; premultiplied RGBA PNG.
    var layerPNGs: [String: Data]

    static func empty() -> StudioDocument {
        StudioDocument(manifest: Manifest(front: .starter(), back: .starter()), layerPNGs: [:])
    }

    func stack(_ view: FigureView) -> LayerStack { view == .front ? manifest.front : manifest.back }

    mutating func setStack(_ stack: LayerStack, for view: FigureView) {
        if view == .front { manifest.front = stack } else { manifest.back = stack }
    }

    static func key(_ view: FigureView, _ id: UUID) -> String { "\(view.rawValue)/\(id.uuidString)" }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var files: [(path: String, data: Data)] = [("manifest.json", try encoder.encode(manifest))]
        for view in FigureView.allCases {
            for layer in stack(view).layers {
                if let png = layerPNGs[Self.key(view, layer.id)] { files.append(("layers/\(Self.key(view, layer.id)).png", png)) }
            }
        }
        return ZipArchive.write(files)
    }

    static func decode(_ data: Data) throws -> StudioDocument {
        let zip = try ZipArchive(data: data)
        guard let manifestData = try zip.contents(of: "manifest.json") else { throw BrushImportError.unsupported("This is not a Croquis Me document.") }
        let manifest = try JSONDecoder().decode(Manifest.self, from: manifestData)
        var pngs: [String: Data] = [:]
        for view in FigureView.allCases {
            let stack = view == .front ? manifest.front : manifest.back
            for layer in stack.layers {
                let key = Self.key(view, layer.id)
                if let png = try zip.contents(of: "layers/\(key).png") { pngs[key] = png }
            }
        }
        return StudioDocument(manifest: manifest, layerPNGs: pngs)
    }
}
