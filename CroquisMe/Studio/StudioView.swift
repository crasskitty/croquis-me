import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The sketching studio for one design: Metal canvas, quick size/opacity, brushes, color, layers, front/back.
struct StudioView: View {
    @Bindable var design: Design
    @StateObject private var controller: StudioController
    @StateObject private var library = BrushLibrary()
    @StateObject private var palettes = PaletteStore()
    @AppStorage(UnitPreference.key) private var unitRaw = LengthUnit.inches.rawValue
    @Environment(\.scenePhase) private var scenePhase

    @State private var showBrushes = false
    @State private var showColor = false
    @State private var showLayers = false
    @State private var fitToken = 0
    @State private var share: ShareFiles?
    @State private var message: String?
    @State private var autosave: Task<Void, Never>?

    init(design: Design) {
        self.design = design
        _controller = StateObject(wrappedValue: StudioController(documentData: design.document))
    }

    private var croquis: Croquis? { design.croquis }
    private var unit: LengthUnit { LengthUnit(rawValue: unitRaw) ?? .inches }

    var body: some View {
        ZStack(alignment: .leading) {
            CanvasRepresentable(controller: controller, fitToken: fitToken)
                .ignoresSafeArea(edges: .bottom)
                .onDrop(of: [.data], isTargeted: nil, perform: handleDrop)
            quickPanel
        }
        // iPad drops a principal toolbar item under the title and the drawing tools.
        // Front | Back sits on the canvas chrome so it stays visible without a menu.
        .safeAreaInset(edge: .top, spacing: 0) {
            figureViewControl
        }
        .studioReadableTitle(design.name)
        .toolbar { toolbar }
        .onAppear(perform: setUp)
        .onDisappear { saveNow() }
        .onChange(of: controller.hasUnsavedChanges) { _, dirty in if dirty { scheduleSave() } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { saveNow() } }
        .onChange(of: controller.view) { _, _ in controller.refreshReference() }
        .sheet(item: $share) { files in ActivityView(items: files.urls) }
        .alert(AppIdentity.displayName, isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    // MARK: - Quick panel (size, opacity, eyedropper), Procreate style

    private var quickPanel: some View {
        VStack(spacing: 14) {
            VerticalSlider(value: sizeBinding, range: 0.5...max(controller.activeBrush.maxSize, 1), label: sizeLabel)
                .frame(height: 200)
            Button {
                controller.tool = controller.tool == .eyedropper ? .brush : .eyedropper
            } label: {
                Image(systemName: "eyedropper")
                    .frame(width: 34, height: 34)
                    .background(controller.tool == .eyedropper ? Studio.madder.opacity(0.3) : Studio.card, in: RoundedRectangle(cornerRadius: 8))
            }
            .accessibilityLabel("Eyedropper")
            VerticalSlider(value: opacityBinding, range: 0.02...1, label: opacityLabel)
                .frame(height: 160)
        }
        .padding(.leading, 10)
    }

    private var sizeBinding: Binding<Double> {
        Binding(get: { controller.activeBrush.size }, set: { value in
            if controller.tool == .eraser { controller.eraserBrush.size = value } else { controller.brush.size = value }
        })
    }

    private var opacityBinding: Binding<Double> {
        Binding(get: { controller.activeBrush.opacity }, set: { value in
            if controller.tool == .eraser { controller.eraserBrush.opacity = value } else { controller.brush.opacity = value }
        })
    }

    private var sizeLabel: String {
        switch controller.tool {
        case .smudge: return "Smudge size"
        case .eraser: return "Eraser size"
        default: return "Brush size"
        }
    }

    private var opacityLabel: String {
        switch controller.tool {
        case .smudge: return "Smudge strength"
        case .fill: return "Fill opacity"
        case .eraser: return "Eraser opacity"
        default: return "Brush opacity"
        }
    }

    @ViewBuilder
    private func mirrorAxisLabel(_ title: String, _ axis: MirrorAxis) -> some View {
        if controller.mirror.axis == axis {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    // MARK: - Toolbar

    /// Front and back are separate layer stacks. The control calls `switchView`.
    private var figureViewSelection: Binding<FigureView> {
        Binding(get: { controller.view }, set: { controller.switchView(to: $0) })
    }

    private var figureViewPicker: some View {
        Picker("Figure view", selection: figureViewSelection) {
            ForEach(FigureView.allCases) { view in
                Text(view.label).tag(view)
            }
        }
        .pickerStyle(.segmented)
    }

    /// Warm gray of the drawing surface, so the switch reads as part of the canvas.
    private var canvasSurround: Color {
        Color(.sRGB, red: 0.86, green: 0.84, blue: 0.81)
    }

    private var figureViewControl: some View {
        figureViewPicker
            .frame(width: 220)
            .padding(5)
            .background(Studio.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Studio.ink.opacity(0.12), lineWidth: 1)
            )
            .accessibilityIdentifier("studio-figure-view")
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(canvasSurround)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Undo", systemImage: "arrow.uturn.backward") { controller.undoLast() }.disabled(!controller.canUndo)
            Button("Redo", systemImage: "arrow.uturn.forward") { controller.redoLast() }.disabled(!controller.canRedo)
            Button {
                showBrushes = true
            } label: {
                Image(systemName: "paintbrush.pointed").symbolVariant(controller.tool == .brush ? .fill : .none)
            }
            .accessibilityLabel("Brushes")
            .popover(isPresented: $showBrushes) { BrushLibraryView(controller: controller, library: library) }
            Button {
                controller.tool = controller.tool == .eraser ? .brush : .eraser
            } label: {
                Image(systemName: "eraser").symbolVariant(controller.tool == .eraser ? .fill : .none)
            }
            .accessibilityLabel("Eraser")
            Button {
                controller.tool = controller.tool == .fill ? .brush : .fill
            } label: {
                Image(systemName: controller.tool == .fill ? "drop.fill" : "drop")
                    .foregroundStyle(controller.tool == .fill ? Studio.madder : Studio.ink)
            }
            .accessibilityLabel("Fill")
            Button {
                controller.tool = controller.tool == .smudge ? .brush : .smudge
            } label: {
                Image(systemName: "hand.draw").symbolVariant(controller.tool == .smudge ? .fill : .none)
                    .foregroundStyle(controller.tool == .smudge ? Studio.madder : Studio.ink)
            }
            .accessibilityLabel("Smudge")
            Menu {
                Toggle(isOn: Binding(get: { controller.mirror.enabled }, set: { controller.mirror.enabled = $0 })) {
                    Text("Mirror").studioFullText()
                }
                Button { controller.setMirrorAxis(.vertical) } label: { mirrorAxisLabel("Vertical", .vertical) }
                Button { controller.setMirrorAxis(.horizontal) } label: { mirrorAxisLabel("Horizontal", .horizontal) }
                Button { controller.setMirrorAxis(.both) } label: { mirrorAxisLabel("Both", .both) }
                Button("Center the axis") { controller.centerMirror() }
                Section("Move it") {
                    Text("Drag the dashed line, or the handle at its end.").studioFullText()
                }
            } label: {
                Image(systemName: controller.mirror.symbolName)
                    .foregroundStyle(controller.mirror.enabled ? Studio.madder : Studio.ink)
            }
            .accessibilityLabel("Mirror")
            Button("Layers", systemImage: "square.3.layers.3d") { showLayers = true }
                .popover(isPresented: $showLayers) { LayersPanel(controller: controller) }
            Button {
                showColor = true
            } label: {
                Circle().fill(controller.color.swiftUI).frame(width: 26, height: 26)
                    .overlay(Circle().stroke(Studio.ink.opacity(0.3), lineWidth: 1))
            }
            .accessibilityLabel("Color")
            .popover(isPresented: $showColor) { ColorPanel(controller: controller, palettes: palettes) }
            Menu {
                Toggle(isOn: $controller.fingerDrawing) {
                    Text("Draw with finger").studioFullText()
                }
                Button("Fit to screen", systemImage: "arrow.up.left.and.arrow.down.right") { fitToken += 1 }
                Divider()
                Button("PNG of this view", systemImage: "photo") { exportPNG() }
                Button("PDF, front and back", systemImage: "doc.richtext") { exportPDF() }
                Button("Front and back side by side (PNG)", systemImage: "rectangle.split.2x1") { exportSideBySide(pdf: false) }
                Button("Front and back side by side (PDF)", systemImage: "rectangle.split.2x1.fill") { exportSideBySide(pdf: true) }
                Button("Blank croquis template (PDF)", systemImage: "figure.stand") { exportTemplate() }
                Button("My Croquis Catalog file with layers", systemImage: "square.stack.3d.up") { exportDocument() }
                Button("Photoshop PSD (coming later)", systemImage: "square.stack") {}.disabled(true)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More")
        }
    }

    // MARK: - Setup and saving

    private func setUp() {
        controller.referenceProvider = { view in
            guard let croquis else { return nil }
            return ImageTools.referenceImage(croquis: croquis, view: view)
        }
        controller.colorUsed = { color in palettes.use(color) }
        controller.refreshReference()
    }

    private func scheduleSave() {
        autosave?.cancel()
        autosave = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, !controller.isStroking else { return }
            saveNow()
        }
    }

    private func saveNow() {
        guard let data = controller.save() else { return }
        design.document = data
        if let image = controller.flattened(includeReference: true) {
            let thumb = UIImage(cgImage: image)
            let size = CGSize(width: 240, height: 320)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            design.thumbnailPNG = UIGraphicsImageRenderer(size: size, format: format).image { _ in thumb.draw(in: CGRect(origin: .zero, size: size)) }.pngData()
        }
        design.updatedAt = Date()
    }

    // MARK: - Import by drag and drop

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            let name = provider.suggestedName ?? "Dropped"
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.data.identifier) { data, _ in
                guard let data else { return }
                DispatchQueue.main.async { importDropped(data: data, name: name, provider: provider) }
            }
        }
        return true
    }

    private func importDropped(data: Data, name: String, provider: NSItemProvider) {
        // suggestedName often lacks the extension; look at the declared types too.
        var filename = name
        if (filename as NSString).pathExtension.isEmpty {
            if provider.hasItemConformingToTypeIdentifier(UTType.procreateBrushSet.identifier) { filename += ".brushset" }
            else if provider.hasItemConformingToTypeIdentifier(UTType.procreateBrush.identifier) { filename += ".brush" }
            else if provider.hasItemConformingToTypeIdentifier(UTType.procreateSwatches.identifier) { filename += ".swatches" }
            else if provider.hasItemConformingToTypeIdentifier(UTType.png.identifier) { filename += ".png" }
        }
        if (filename as NSString).pathExtension.lowercased() == "swatches" {
            do {
                let imported = try SwatchesImporter.palettes(from: data, fallbackName: name)
                palettes.palettes.append(contentsOf: imported)
                message = "Imported \(imported.count) palette(s)."
            } catch { message = error.localizedDescription }
            return
        }
        do {
            let result = try BrushImporter.importFile(data: data, filename: filename)
            library.add(result.brushes)
            if let first = result.brushes.first { controller.brush = first; controller.tool = .brush }
            message = (["Imported \(result.brushes.count) brush(es)."] + result.notes).joined(separator: "\n")
        } catch { message = error.localizedDescription }
    }

    // MARK: - Export

    private func image(_ view: FigureView, reference: Bool = true) -> UIImage? {
        controller.flattened(view, includeReference: reference).map { UIImage(cgImage: $0) }
    }

    private func exportPNG() {
        guard let image = image(controller.view), let url = ExportService.png(image, name: "\(design.name) \(controller.view.label)") else { return }
        share = ShareFiles(urls: [url])
    }

    private func exportPDF() {
        guard let croquis, let front = image(.front), let back = image(.back) else { return }
        let pages = [(front, ExportService.caption(for: croquis, view: .front, unit: unit)), (back, ExportService.caption(for: croquis, view: .back, unit: unit))]
        if let url = ExportService.pdf(pages: pages.map { (image: $0.0, caption: $0.1) }, name: design.name) { share = ShareFiles(urls: [url]) }
    }

    private func exportSideBySide(pdf: Bool) {
        guard let croquis, let front = image(.front), let back = image(.back) else { return }
        let combined = ExportService.sideBySide(front, back)
        let name = "\(design.name) front and back"
        let url = pdf
            ? ExportService.pdf(pages: [(image: combined, caption: ExportService.caption(for: croquis, view: .front, unit: unit))], name: name, landscape: true)
            : ExportService.png(combined, name: name)
        if let url { share = ShareFiles(urls: [url]) }
    }

    private func exportTemplate() {
        guard let croquis else { return }
        let front = ImageTools.figureImage(croquis: croquis, view: .front, style: .template)
        let back = ImageTools.figureImage(croquis: croquis, view: .back, style: .template)
        let pages: [(image: UIImage, caption: String)] = [
            (ExportService.sideBySide(front, back), ExportService.caption(for: croquis, view: .front, unit: unit)),
            (front, ExportService.caption(for: croquis, view: .front, unit: unit)),
            (back, ExportService.caption(for: croquis, view: .back, unit: unit))
        ]
        if let url = ExportService.pdf(pages: pages, name: "\(croquis.name) template") { share = ShareFiles(urls: [url]) }
    }

    private func exportDocument() {
        guard let data = controller.save(), let url = ExportService.data(data, name: design.name, ext: StudioDocument.fileExtension) else { return }
        share = ShareFiles(urls: [url])
    }
}
