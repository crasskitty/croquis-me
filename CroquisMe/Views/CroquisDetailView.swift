import SwiftData
import SwiftUI

struct CroquisDetailView: View {
    @Bindable var croquis: Croquis
    @Environment(\.modelContext) private var context
    @AppStorage(UnitPreference.key) private var unitRaw = LengthUnit.inches.rawValue
    @State private var showInputs = false
    @State private var openDesign: Design?
    @State private var share: ShareFiles?
    @FocusState private var nameFocused: Bool

    private var unit: LengthUnit { LengthUnit(rawValue: unitRaw) ?? .inches }

    private var missingHeightNote: String {
        let phrase = LengthUnit.heightNote(inches: ProportionResolver.assumedHeightInches)
        return "No height yet, so sizes assume \(phrase). Add your height for true proportions."
    }

    /// A labeled bordered field, so the croquis name does not read as a heading.
    private var nameField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Name")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Studio.inkSecondary)
                .studioFullText()
            TextField("Croquis name", text: $croquis.name)
                .textFieldStyle(.roundedBorder)
                .font(.body)
                .textInputAutocapitalization(.words)
                .focused($nameFocused)
                .onSubmit(normalizeName)
                .onChange(of: nameFocused) { _, focused in
                    if !focused { normalizeName() }
                }
        }
        .accessibilityElement(children: .contain)
    }

    private func normalizeName() {
        let trimmed = croquis.name.trimmingCharacters(in: .whitespacesAndNewlines)
        croquis.name = trimmed.isEmpty ? "My croquis" : trimmed
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 20) {
                    FrontBackPreview(croquis: croquis)
                        .frame(height: 420)
                        .studioCard()
                    VStack(alignment: .leading, spacing: 14) {
                        nameField
                        Text(croquis.inputSummary)
                            .foregroundStyle(Studio.inkSecondary)
                            .studioFullText()
                        if croquis.resolved.heightWasAssumed {
                            Label {
                                Text(missingHeightNote).studioFullText()
                            } icon: {
                                Image(systemName: "info.circle")
                            }
                            .font(.caption).foregroundStyle(Studio.inkSecondary)
                        }
                        Button("Measurements", systemImage: "ruler") { showInputs = true }
                            .buttonStyle(MadderButtonStyle())
                        figureControls
                    }
                    .frame(maxWidth: 360)
                }

                HStack {
                    Text("Designs")
                        .font(Studio.serif(.title3, weight: .semibold))
                        .foregroundStyle(Studio.ink)
                        .studioFullText()
                    Spacer()
                    Button("Blank template", systemImage: "printer") { exportTemplate() }
                    Button("New design", systemImage: "plus") { newDesign() }
                        .buttonStyle(.borderedProminent)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 16)], spacing: 16) {
                    ForEach(croquis.designs.sorted { $0.updatedAt > $1.updatedAt }) { design in
                        Button { openDesign = design } label: { designCard(design) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Delete", systemImage: "trash", role: .destructive) { context.delete(design) }
                            }
                    }
                }
                if croquis.designs.isEmpty {
                    Text("Start a design to sketch garments over this figure with Apple Pencil.")
                        .foregroundStyle(Studio.inkSecondary)
                        .studioFullText()
                }
            }
            .padding(24)
        }
        .studioScreen()
        .studioReadableTitle(croquis.name)
        .navigationDestination(item: $openDesign) { design in StudioView(design: design) }
        .sheet(isPresented: $showInputs) { BodyInputView(croquis: croquis) }
        .sheet(item: $share) { files in ActivityView(items: files.urls) }
    }

    private var figureControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Proportions", selection: Binding(get: { croquis.mode }, set: { croquis.mode = $0 })) {
                ForEach(FigureMode.allCases) { Text($0.label).studioFullText(alignment: .center).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Pose", selection: Binding(get: { croquis.pose }, set: { croquis.pose = $0 })) {
                ForEach(FigurePose.allCases) { Text($0.label).studioFullText(alignment: .center).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle(isOn: Binding(get: { croquis.style.outlineOnly }, set: { croquis.style.outlineOnly = $0 })) {
                Text("Outline only").studioFullText()
            }
            Toggle(isOn: Binding(get: { croquis.style.showGuides }, set: { croquis.style.showGuides = $0 })) {
                Text("Guide lines").studioFullText()
            }
            HStack(alignment: .firstTextBaseline) {
                Text("Line").font(.caption).foregroundStyle(Studio.ink).fixedSize()
                Slider(value: Binding(get: { croquis.style.lineWeight }, set: { croquis.style.lineWeight = $0 }), in: 0.5...6)
            }
            if !croquis.style.outlineOnly {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(SkinTone.palette) { tone in
                            Button { croquis.style.skinHex = tone.hex } label: {
                                Circle().fill(Color(hexString: tone.hex)).frame(width: 28, height: 28)
                                    .overlay(Circle().stroke(croquis.style.skinHex == tone.hex ? Studio.madder : Studio.ink.opacity(0.2), lineWidth: 2))
                            }
                            .accessibilityLabel(tone.name)
                        }
                    }
                }
            }
        }
    }

    private func designCard(_ design: Design) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let png = design.thumbnailPNG, let image = UIImage(data: png) {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    FigurePreview(figure: croquis.figure(.front), style: croquis.style).opacity(0.5)
                }
            }
            .frame(height: 200)
            .frame(maxWidth: .infinity)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
            Text(design.name).font(.subheadline.weight(.semibold)).foregroundStyle(Studio.ink).studioFullText()
            Text(design.updatedAt, style: .date).font(.caption).foregroundStyle(Studio.inkSecondary).studioFullText()
        }
        .studioCard()
    }

    private func newDesign() {
        let design = Design(name: "Design \(croquis.designs.count + 1)", croquis: croquis)
        context.insert(design)
        croquis.touch()
        openDesign = design
    }

    private func exportTemplate() {
        let front = ImageTools.figureImage(croquis: croquis, view: .front, style: .template)
        let back = ImageTools.figureImage(croquis: croquis, view: .back, style: .template)
        let caption = ExportService.caption(for: croquis, view: .front, unit: unit)
        if let url = ExportService.pdf(pages: [(ExportService.sideBySide(front, back), caption), (front, caption), (back, caption)], name: "\(croquis.name) template") {
            share = ShareFiles(urls: [url])
        }
    }
}
