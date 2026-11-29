import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let procreateBrush = UTType(importedAs: "com.ashleyneale.croquisme.procreate-brush")
    static let procreateBrushSet = UTType(importedAs: "com.ashleyneale.croquisme.procreate-brushset")
    static let procreateSwatches = UTType(importedAs: "com.ashleyneale.croquisme.procreate-swatches")
    static let croquisBrush = UTType(exportedAs: "com.ashleyneale.croquisme.brush")
    static let croquisDocument = UTType(exportedAs: "com.ashleyneale.croquisme.document")
}

// MARK: - Vertical slider (Procreate-style quick size and opacity)

struct VerticalSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var label: String

    var body: some View {
        GeometryReader { geo in
            let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .bottom) {
                Capsule().fill(Studio.card.opacity(0.95))
                Capsule().fill(Studio.madder.opacity(0.35))
                    .frame(height: max(geo.size.width, geo.size.height * fraction))
            }
            .overlay(Capsule().stroke(Studio.ink.opacity(0.15)))
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let f = 1 - min(max(drag.location.y / geo.size.height, 0), 1)
                value = range.lowerBound + f * (range.upperBound - range.lowerBound)
            })
        }
        .frame(width: 34)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(String(format: "%.0f", value))
        .accessibilityAdjustableAction { direction in
            let step = (range.upperBound - range.lowerBound) / 20
            value = min(max(value + (direction == .increment ? step : -step), range.lowerBound), range.upperBound)
        }
    }
}

// MARK: - Brush thumbnails

struct BrushTipImage: View {
    var brush: Brush

    var body: some View {
        Group {
            if let png = brush.shapePNG, let image = UIImage(data: png) {
                Image(uiImage: image).resizable().scaledToFit().colorInvert()
            } else {
                Circle().fill(Studio.ink).padding(brush.hardness > 0.5 ? 6 : 2).blur(radius: (1 - brush.hardness) * 4)
            }
        }
        .frame(width: 40, height: 40)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Studio.ink.opacity(0.1)))
    }
}

// MARK: - Brush library

struct BrushLibraryView: View {
    @ObservedObject var controller: StudioController
    @ObservedObject var library: BrushLibrary
    @State private var importing = false
    @State private var message: String?
    @State private var editing: Brush?
    @State private var shareURL: ShareFiles?

    var body: some View {
        NavigationStack {
            List {
                ForEach(library.categories, id: \.self) { category in
                    Section {
                        ForEach(library.brushes(in: category)) { brush in
                            Button {
                                if brush.isEraserDefault {
                                    controller.eraserBrush = brush
                                    controller.tool = .eraser
                                } else {
                                    controller.brush = brush
                                    controller.tool = .brush
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    BrushTipImage(brush: brush)
                                    VStack(alignment: .leading) {
                                        Text(brush.name).foregroundStyle(Studio.ink).studioFullText()
                                        Text(brush.source).font(.caption).foregroundStyle(Studio.inkSecondary).studioFullText()
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    if controller.activeBrush.id == brush.id { Image(systemName: "checkmark").foregroundStyle(Studio.madder) }
                                }
                            }
                            .contextMenu {
                                Button("Edit settings", systemImage: "slider.horizontal.3") { editing = brush }
                                Button("Share brush", systemImage: "square.and.arrow.up") { share(brush) }
                                if !library.isBuiltIn(brush) {
                                    Button("Delete", systemImage: "trash", role: .destructive) { library.delete(brush) }
                                }
                            }
                        }
                    } header: {
                        Text(category).studioFullText()
                    }
                }
            }
            .studioReadableTitle("Brushes")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Import", systemImage: "square.and.arrow.down") { importing = true }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Edit", systemImage: "slider.horizontal.3") { editing = controller.activeBrush }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.procreateBrush, .procreateBrushSet, .croquisBrush, .png, .jpeg, .json, .data], allowsMultipleSelection: true) { result in
                importFiles(result)
            }
            .alert("Brushes", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: { Text(message ?? "") }
            .sheet(item: $editing) { brush in
                BrushSettingsView(brush: brush) { edited in
                    library.upsert(edited)
                    if edited.isEraserDefault { controller.eraserBrush = edited } else { controller.brush = edited }
                }
            }
            .sheet(item: $shareURL) { files in ActivityView(items: files.urls) }
        }
        .frame(minWidth: 360, minHeight: 520)
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result else { return }
        var imported = 0
        var notes: [String] = []
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let result = try BrushImporter.importFile(data: data, filename: url.lastPathComponent)
                library.add(result.brushes)
                imported += result.brushes.count
                notes += result.notes
            } catch {
                notes.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        message = (["Imported \(imported) brush\(imported == 1 ? "" : "es")."] + notes).joined(separator: "\n")
    }

    private func share(_ brush: Brush) {
        guard let data = try? brush.exportJSON() else { return }
        let safe = brush.name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).\(Brush.fileExtension)")
        try? data.write(to: url, options: .atomic)
        shareURL = ShareFiles(urls: [url])
    }
}

// MARK: - Brush settings

struct BrushSettingsView: View {
    @State var brush: Brush
    var onSave: (Brush) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Brush") {
                    TextField("Name", text: $brush.name)
                    TextField("Category", text: $brush.category)
                    HStack {
                        BrushTipImage(brush: brush)
                        Text(brush.shapePNG == nil ? "Round tip" : "Image tip").studioFullText()
                    }
                    if brush.shapePNG == nil { slider("Hardness", $brush.hardness, 0...1) }
                }
                Section("Stroke") {
                    slider("Size (px)", $brush.size, 0.5...brush.maxSize)
                    slider("Minimum size", $brush.minSizeFraction, 0...1)
                    slider("Opacity (whole stroke)", $brush.opacity, 0...1)
                    slider("Flow (each stamp)", $brush.flow, 0.005...1)
                    slider("Spacing", $brush.spacing, 0.01...2)
                    slider("StreamLine", $brush.streamline, 0...1)
                    slider("Taper start (px)", $brush.taperStart, 0...300)
                    slider("Taper end (px)", $brush.taperEnd, 0...300)
                }
                Section("Apple Pencil") {
                    slider("Pressure → size", $brush.pressureSize, -1...1)
                    slider("Pressure → opacity", $brush.pressureOpacity, -1...1)
                    slider("Pressure curve", $brush.pressureGamma, 0.2...3)
                    slider("Tilt → size", $brush.tiltSize, -1...1)
                    slider("Tilt → opacity", $brush.tiltOpacity, -1...1)
                    slider("Speed → size", $brush.velocitySize, -1...1)
                    slider("Speed → opacity", $brush.velocityOpacity, -1...1)
                }
                Section("Shape") {
                    Picker("Rotation", selection: $brush.rotationMode) {
                        ForEach(BrushRotationMode.allCases) { Text($0.label).studioFullText().tag($0) }
                    }
                    slider("Angle (°)", $brush.angle, -180...180)
                    slider("Roundness", $brush.roundness, 0.05...1)
                    slider("Size jitter", $brush.jitterSize, 0...1)
                    slider("Opacity jitter", $brush.jitterOpacity, 0...1)
                    slider("Angle jitter", $brush.jitterAngle, 0...1)
                    slider("Scatter", $brush.scatter, 0...3)
                }
                Section("Grain") {
                    if brush.grainPNG == nil {
                        Text("No grain texture").foregroundStyle(Studio.inkSecondary).studioFullText()
                    } else {
                        slider("Grain scale", $brush.grainScale, 0.1...5)
                        slider("Grain depth", $brush.grainDepth, 0...1)
                        Toggle(isOn: $brush.grainMovesWithStroke) {
                            Text("Grain moves with stroke").studioFullText()
                        }
                    }
                }
                Section {
                    slider("Wet mix", $brush.wetMix, 0...1)
                } header: { Text("Wet mix").studioFullText() } footer: {
                    Text("Stored and imported from Procreate, but not painted yet. Coming in a later version.").studioFullText()
                }
            }
            .studioReadableTitle(brush.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { var b = brush; b.sanitize(); onSave(b); dismiss() }
                }
            }
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .foregroundStyle(Studio.ink)
                    .studioFullText()
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(String(format: abs(value.wrappedValue) >= 10 ? "%.0f" : "%.2f", value.wrappedValue))
                    .monospacedDigit().foregroundStyle(Studio.inkSecondary)
                    .fixedSize()
            }
            Slider(value: value, in: range)
        }
    }
}

// MARK: - Color

struct ColorWheel: View {
    @Binding var color: HSBColor

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let ring = side * 0.12
            let squareSide = (side - ring * 2) * 0.68
            ZStack {
                Circle()
                    .strokeBorder(AngularGradient(gradient: Gradient(colors: (0...12).map { Color(hue: Double($0) / 12, saturation: 1, brightness: 1) }), center: .center, angle: .degrees(0)), lineWidth: ring)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                        let dx = drag.location.x - side / 2, dy = drag.location.y - side / 2
                        var angle = atan2(dy, dx) / (2 * .pi)
                        if angle < 0 { angle += 1 }
                        color.hue = angle
                    })
                ZStack {
                    LinearGradient(colors: [.white, Color(hue: color.hue, saturation: 1, brightness: 1)], startPoint: .leading, endPoint: .trailing)
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                }
                .frame(width: squareSide, height: squareSide)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    Circle().stroke(.white, lineWidth: 2).shadow(radius: 1).frame(width: 16, height: 16)
                        .position(x: color.saturation * squareSide, y: (1 - color.brightness) * squareSide)
                )
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    color.saturation = min(max(drag.location.x / squareSide, 0), 1)
                    color.brightness = 1 - min(max(drag.location.y / squareSide, 0), 1)
                })
                Circle().stroke(.white, lineWidth: 3).shadow(radius: 1)
                    .frame(width: ring * 0.8, height: ring * 0.8)
                    .position(x: side / 2 + cos(color.hue * 2 * .pi) * (side / 2 - ring / 2),
                              y: side / 2 + sin(color.hue * 2 * .pi) * (side / 2 - ring / 2))
                    .allowsHitTesting(false)
            }
            .frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

extension HSBColor {
    var swiftUI: Color { Color(hue: hue, saturation: saturation, brightness: brightness, opacity: alpha) }
}

struct ColorPanel: View {
    @ObservedObject var controller: StudioController
    @ObservedObject var palettes: PaletteStore
    @State private var hexText = ""
    @State private var importing = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ColorWheel(color: $controller.color).frame(maxWidth: 300).frame(maxWidth: .infinity)
                    HStack {
                        RoundedRectangle(cornerRadius: 8).fill(controller.color.swiftUI).frame(width: 44, height: 44)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Studio.ink.opacity(0.15)))
                        TextField("#RRGGBB", text: $hexText)
                            .textInputAutocapitalization(.characters).autocorrectionDisabled()
                            .onSubmit { if let c = HSBColor(hex: hexText) { controller.color = c } }
                            .textFieldStyle(.roundedBorder)
                        Button("Eyedropper", systemImage: "eyedropper") { controller.tool = .eyedropper }
                            .labelStyle(.iconOnly)
                    }
                    slider("Hue", $controller.color.hue)
                    slider("Saturation", $controller.color.saturation)
                    slider("Brightness", $controller.color.brightness)

                    if !palettes.recent.isEmpty {
                        Text("Recent").font(.caption).foregroundStyle(Studio.inkSecondary).studioFullText()
                        swatchRow(palettes.recent)
                    }
                    ForEach($palettes.palettes) { $palette in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(palette.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Studio.ink)
                                    .studioFullText()
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Spacer()
                                Menu {
                                    Button("Add current color", systemImage: "plus") { palette.colors.append(controller.color) }
                                    Button("Delete palette", systemImage: "trash", role: .destructive) {
                                        palettes.palettes.removeAll { $0.id == palette.id }
                                    }
                                } label: { Image(systemName: "ellipsis.circle") }
                            }
                            swatchRow(palette.colors)
                        }
                    }
                    HStack {
                        Button("New palette", systemImage: "plus") {
                            palettes.palettes.append(Palette(name: "Palette \(palettes.palettes.count + 1)", colors: [controller.color]))
                        }
                        Spacer()
                        Button("Import .swatches", systemImage: "square.and.arrow.down") { importing = true }
                    }
                }
                .padding()
            }
            .studioReadableTitle("Color")
            .onAppear { hexText = controller.color.hex }
            .onChange(of: controller.color) { _, new in hexText = new.hex }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.procreateSwatches, .data], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                var notes: [String] = []
                for url in urls {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let imported = try SwatchesImporter.palettes(from: Data(contentsOf: url), fallbackName: url.deletingPathExtension().lastPathComponent)
                        palettes.palettes.append(contentsOf: imported)
                        notes.append("Imported \(imported.count) palette(s) from \(url.lastPathComponent).")
                    } catch { notes.append("\(url.lastPathComponent): \(error.localizedDescription)") }
                }
                message = notes.joined(separator: "\n")
            }
            .alert("Palettes", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: { Text(message ?? "") }
        }
        .frame(minWidth: 340, minHeight: 600)
    }

    private func slider(_ title: String, _ value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Studio.ink)
                .studioFullText()
            Slider(value: value, in: 0...1)
        }
    }

    private func swatchRow(_ colors: [HSBColor]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 6), count: 9), alignment: .leading, spacing: 6) {
            ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                Button { controller.color = color } label: {
                    RoundedRectangle(cornerRadius: 6).fill(color.swiftUI).frame(width: 30, height: 30)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Studio.ink.opacity(0.12)))
                }
                .accessibilityLabel(color.hex)
            }
        }
    }
}

// MARK: - Layers

struct LayersPanel: View {
    @ObservedObject var controller: StudioController
    /// Layer whose name is being edited in the row. Nil while the list is only showing names.
    @State private var renamingID: UUID?
    @State private var newName = ""
    @FocusState private var nameFieldFocused: Bool
    @AppStorage("croquis.layersPanelGuideSeen") private var guideSeen = false
    @State private var showGuide = false

    var body: some View {
        NavigationStack {
            List {
                if showGuide {
                    Section {
                        Text("Touch and hold a layer to rename it, delete it, duplicate it, or merge it.").studioFullText()
                        Text("The three lines on the right are for dragging to change the order. They are not a menu.").studioFullText()
                        Button("Got it") {
                            guideSeen = true
                            showGuide = false
                        }
                    } header: {
                        Text("How layers work").studioFullText()
                    }
                }
                Section {
                    ForEach(controller.stack.layers.reversed()) { layer in
                        row(layer)
                    }
                    .onMove { source, destination in
                        // The list shows the top layer first.
                        guard let first = source.first else { return }
                        let id = Array(controller.stack.layers.reversed())[first].id
                        controller.moveLayer(id, toTopIndex: destination > first ? destination - 1 : destination)
                    }
                } footer: {
                    if controller.stack.layers.count == 1 {
                        Text("The last layer stays.").studioFullText()
                    }
                }
                Section {
                    Toggle(isOn: Binding(get: { controller.stack.showReference }, set: { controller.setReference(show: $0) })) {
                        Text("Show croquis").studioFullText()
                    }
                    HStack(alignment: .firstTextBaseline) {
                        Text("Opacity").font(.caption).foregroundStyle(Studio.ink).fixedSize()
                        Slider(value: Binding(get: { controller.stack.referenceOpacity }, set: { controller.setReference(opacity: $0) }), in: 0.05...1)
                    }
                } header: {
                    Text("Croquis (locked reference)").studioFullText()
                }
                if let active = controller.stack.activeLayer {
                    Section {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Opacity").font(.caption).foregroundStyle(Studio.ink).fixedSize()
                            Slider(value: Binding(get: { active.opacity }, set: { controller.setLayerOpacity(active.id, $0) }), in: 0...1)
                        }
                        Picker("Blend mode", selection: Binding(get: { active.blendMode }, set: { mode in controller.updateLayer(active.id) { $0.blendMode = mode } })) {
                            ForEach(LayerBlendMode.allCases) { Text($0.label).studioFullText().tag($0) }
                        }
                        Toggle(isOn: Binding(get: { active.alphaLocked }, set: { value in controller.updateLayer(active.id) { $0.alphaLocked = value } })) {
                            Text("Alpha lock").studioFullText()
                        }
                        Toggle(isOn: Binding(get: { active.isLocked }, set: { value in controller.updateLayer(active.id) { $0.isLocked = value } })) {
                            Text("Lock layer").studioFullText()
                        }
                    } header: {
                        Text(active.name).studioFullText()
                    }
                }
            }
            // The reorder handle takes the row's touches, so it is hidden while the name field is up.
            // An alert attached to this list does not present inside the studio popover on iPad.
            .environment(\.editMode, .constant(renamingID == nil ? .active : .inactive))
            .studioReadableTitle("Layers · \(controller.view.label)")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Layer tips", systemImage: "questionmark.circle") { showGuide = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add layer", systemImage: "plus") { controller.addLayer() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { commitRename() }
                }
            }
        }
        .frame(minWidth: 360, minHeight: 560)
        .onAppear { if !guideSeen { showGuide = true } }
        .onDisappear { commitRename() }
        .onChange(of: controller.stack.activeLayerID) { _, id in
            guard let renamingID, renamingID != id else { return }
            commitRename()
        }
    }

    private func beginRename(_ layer: LayerInfo) {
        if renamingID == layer.id {
            nameFieldFocused = true
            return
        }
        let previousID = renamingID
        let previousDraft = newName
        newName = layer.name
        renamingID = layer.id
        controller.selectLayer(layer.id)
        if let previousID {
            storeName(previousDraft, for: previousID)
        }
    }

    private func commitRename() {
        guard let id = renamingID else { return }
        let draft = newName
        renamingID = nil
        nameFieldFocused = false
        storeName(draft, for: id)
    }

    private func delete(_ layer: LayerInfo) {
        guard controller.stack.layers.count > 1 else { return }
        if renamingID == layer.id {
            renamingID = nil
            nameFieldFocused = false
        }
        controller.deleteLayer(layer.id)
    }

    /// Blank names are left unchanged so a cleared field does not wipe the row.
    private func storeName(_ draft: String, for id: UUID) {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        controller.updateLayer(id) { $0.name = trimmed }
    }

    @ViewBuilder
    private func row(_ layer: LayerInfo) -> some View {
        let isActive = controller.stack.activeLayerID == layer.id
        let isRenaming = renamingID == layer.id
        if isRenaming {
            rowContents(layer, isActive: isActive, isRenaming: true)
                .listRowBackground(isActive ? Studio.madder.opacity(0.12) : Color.clear)
        } else {
            rowContents(layer, isActive: isActive, isRenaming: false)
                .contentShape(Rectangle())
                .onTapGesture { controller.selectLayer(layer.id) }
                .listRowBackground(isActive ? Studio.madder.opacity(0.12) : Color.clear)
                .contextMenu { layerMenu(layer) }
        }
    }

    private func rowContents(_ layer: LayerInfo, isActive: Bool, isRenaming: Bool) -> some View {
        HStack(spacing: 10) {
            Button {
                controller.updateLayer(layer.id) { $0.isVisible.toggle() }
            } label: {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(layer.isVisible ? "Hide \(layer.name)" : "Show \(layer.name)")
            VStack(alignment: .leading, spacing: 2) {
                if isRenaming {
                    TextField("Layer name", text: $newName)
                        .fontWeight(.semibold)
                        .textFieldStyle(.plain)
                        .focused($nameFieldFocused)
                        .submitLabel(.done)
                        .onSubmit { commitRename() }
                        .onAppear { DispatchQueue.main.async { nameFieldFocused = true } }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Studio.card, in: RoundedRectangle(cornerRadius: 6))
                        .accessibilityLabel("Layer name")
                } else {
                    Text(layer.name)
                        .fontWeight(isActive ? .semibold : .regular)
                        .foregroundStyle(Studio.ink)
                        .studioFullText()
                        .onTapGesture {
                            if isActive { beginRename(layer) } else { controller.selectLayer(layer.id) }
                        }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint(isActive ? "Renames this layer" : "Selects this layer")
                }
                Text("\(layer.blendMode.label) · \(Int(layer.opacity * 100))%")
                    .font(.caption)
                    .foregroundStyle(Studio.inkSecondary)
                    .studioFullText()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if layer.alphaLocked { Image(systemName: "checkerboard.rectangle").foregroundStyle(Studio.inkSecondary) }
            if layer.isLocked { Image(systemName: "lock.fill").foregroundStyle(Studio.inkSecondary) }
            if isRenaming {
                Button { commitRename() } label: {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Studio.madder)
                        .frame(width: 32, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Save layer name")
            } else if isActive {
                Button { beginRename(layer) } label: {
                    Image(systemName: "pencil")
                        .foregroundStyle(Studio.inkSecondary)
                        .frame(width: 32, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Rename \(layer.name)")
                deleteButton(layer)
            }
        }
    }

    private var canDeleteLayer: Bool { controller.stack.layers.count > 1 }

    private func deleteButton(_ layer: LayerInfo) -> some View {
        Button { delete(layer) } label: {
            Image(systemName: "trash")
                .foregroundStyle(canDeleteLayer ? Studio.inkSecondary : Studio.inkSecondary.opacity(0.35))
                .frame(width: 32, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!canDeleteLayer)
        .accessibilityLabel(canDeleteLayer ? "Delete \(layer.name)" : "The last layer stays")
    }

    @ViewBuilder
    private func layerMenu(_ layer: LayerInfo) -> some View {
        Button("Rename", systemImage: "pencil") { beginRename(layer) }
        Button("Duplicate", systemImage: "plus.square.on.square") { controller.duplicateLayer(layer.id) }
        Button("Merge down", systemImage: "square.3.layers.3d.down.right") { controller.mergeDown(layer.id) }
        Button("Clear", systemImage: "eraser") { controller.clearLayer(layer.id) }
        Button("Move up", systemImage: "arrow.up") { controller.moveLayer(layer.id, by: 1) }
        Button("Move down", systemImage: "arrow.down") { controller.moveLayer(layer.id, by: -1) }
        if canDeleteLayer {
            Button("Delete", systemImage: "trash", role: .destructive) { delete(layer) }
        } else {
            Button("The last layer stays", systemImage: "trash") {}
                .disabled(true)
        }
    }
}
