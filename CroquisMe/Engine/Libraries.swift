import Combine
import Foundation

/// Brushes and palettes, saved as JSON in Application Support. Built-in presets are always present.
final class BrushLibrary: ObservableObject {
    @Published private(set) var userBrushes: [Brush] = []
    let presets = BrushPresets.all

    private let url: URL

    init(directory: URL? = nil) {
        let base = directory ?? (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("Brushes.json")
        if let data = try? Data(contentsOf: url), let brushes = try? JSONDecoder().decode([Brush].self, from: data) {
            userBrushes = brushes
        }
    }

    var all: [Brush] { presets + userBrushes }

    var categories: [String] {
        var seen: [String] = []
        for brush in all where !seen.contains(brush.category) { seen.append(brush.category) }
        return seen
    }

    func brushes(in category: String) -> [Brush] { all.filter { $0.category == category } }

    func add(_ brushes: [Brush]) {
        userBrushes.append(contentsOf: brushes)
        save()
    }

    /// Saves edits to a user brush, or a copy of a built-in one.
    func upsert(_ brush: Brush) {
        if let index = userBrushes.firstIndex(where: { $0.id == brush.id }) {
            userBrushes[index] = brush
        } else if presets.contains(where: { $0.id == brush.id }) {
            var copy = brush.withNewID()
            copy.name += " (edited)"
            copy.category = "My brushes"
            userBrushes.append(copy)
        } else {
            userBrushes.append(brush)
        }
        save()
    }

    func delete(_ brush: Brush) {
        userBrushes.removeAll { $0.id == brush.id }
        save()
    }

    func isBuiltIn(_ brush: Brush) -> Bool { presets.contains { $0.id == brush.id } }

    private func save() {
        if let data = try? JSONEncoder().encode(userBrushes) { try? data.write(to: url, options: .atomic) }
    }
}

final class PaletteStore: ObservableObject {
    @Published var palettes: [Palette] = [] { didSet { save() } }
    @Published var recent: [HSBColor] = [] { didSet { saveRecent() } }

    private let url: URL
    private let recentKey = "recentColors.v1"

    init(directory: URL? = nil) {
        let base = directory ?? (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("Palettes.json")
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode([Palette].self, from: data) {
            palettes = saved
        } else {
            palettes = [.fashionBasics, .rave]
        }
        if let data = UserDefaults.standard.data(forKey: recentKey), let colors = try? JSONDecoder().decode([HSBColor].self, from: data) {
            recent = colors
        }
    }

    func use(_ color: HSBColor) {
        recent.removeAll { $0.hex == color.hex }
        recent.insert(color, at: 0)
        if recent.count > 12 { recent.removeLast(recent.count - 12) }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(palettes) { try? data.write(to: url, options: .atomic) }
    }

    private func saveRecent() {
        if let data = try? JSONEncoder().encode(recent) { UserDefaults.standard.set(data, forKey: recentKey) }
    }
}
