import SwiftData
import SwiftUI

struct CroquisDetailView: View {
    @Bindable var croquis: Croquis
    @Environment(\.modelContext) private var context
    @AppStorage(UnitPreference.key) private var unitRaw = LengthUnit.inches.rawValue
    @State private var showInputs = false
    @State private var showGenerate = false
    @State private var openDesign: Design?
    @State private var share: ShareFiles?

    private var unit: LengthUnit { LengthUnit(rawValue: unitRaw) ?? .inches }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 20) {
                    FrontBackPreview(croquis: croquis)
                        .frame(maxWidth: .infinity)
                        .frame(height: 420)
                        .studioCard()
                    VStack(alignment: .leading, spacing: 14) {
                        TextField("Name", text: $croquis.name).font(Studio.serif(.title2))
                        Text(croquis.inputSummary).foregroundStyle(Studio.inkSecondary)
                        if croquis.resolved.heightWasAssumed {
                            Label("No height yet, so sizes assume 65 in (165 cm). Add your height for true proportions.", systemImage: "info.circle")
                                .font(.caption).foregroundStyle(Studio.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Button { showInputs = true } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: "ruler")
                                Text("Photo and measurements")
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(nil)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .buttonStyle(MadderButtonStyle())
                        figureControls
                    }
                    // The figure used to take the spare width and squeeze this column
                    // until the segmented labels ellipsized. Keep enough room for the
                    // longest label, and let the figure shrink instead.
                    .frame(minWidth: 300, idealWidth: 340, maxWidth: 360, alignment: .leading)
                    .layoutPriority(1)
                }

                HStack {
                    Text("Designs").font(Studio.serif(.title3, weight: .semibold))
                    Spacer()
                    Button("AI rendering", systemImage: "sparkles") { showGenerate = true }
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
                }
            }
            .padding(24)
        }
        .studioScreen()
        .navigationTitle(croquis.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $openDesign) { design in StudioView(design: design) }
        .sheet(isPresented: $showInputs) { BodyInputView(croquis: croquis) }
        .sheet(isPresented: $showGenerate) { GenerateSheet(croquis: croquis) }
        .sheet(item: $share) { files in ActivityView(items: files.urls) }
    }

    private var figureControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            choiceRow("Sex", selection: Binding(get: { croquis.sex }, set: { croquis.sex = $0 }), options: FigureSex.allCases)
            choiceRow("Proportions", selection: Binding(get: { croquis.mode }, set: { croquis.mode = $0 }), options: FigureMode.allCases)
            choiceRow("Pose", selection: Binding(get: { croquis.pose }, set: { croquis.pose = $0 }), options: FigurePose.allCases)
            Toggle("Outline only", isOn: Binding(get: { croquis.style.outlineOnly }, set: { croquis.style.outlineOnly = $0 }))
            Toggle("Guide lines", isOn: Binding(get: { croquis.style.showGuides }, set: { croquis.style.showGuides = $0 }))
            HStack {
                Text("Line").font(.caption)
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

    /// Full words on their own chips. A chip wraps to the next line instead of
    /// shrinking, so a narrow column never turns "Fashion (9 heads)" into an ellipsis.
    private func choiceRow<Option: Identifiable & Hashable>(
        _ title: String,
        selection: Binding<Option>,
        options: [Option]
    ) -> some View where Option: LabeledChoice {
        ChoiceWrap(spacing: 8) {
            ForEach(options) { option in
                let chosen = selection.wrappedValue == option
                Button {
                    selection.wrappedValue = option
                } label: {
                    Text(option.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(chosen ? Studio.onMadder : Studio.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(nil)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(chosen ? Studio.madderFill : Studio.ink.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title), \(option.label)")
                .accessibilityAddTraits(chosen ? .isSelected : [])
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
            Text(design.name).font(.subheadline.weight(.semibold)).foregroundStyle(Studio.ink)
            Text(design.updatedAt, style: .date).font(.caption).foregroundStyle(Studio.inkSecondary)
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

private protocol LabeledChoice {
    var label: String { get }
}

extension FigureSex: LabeledChoice {}
extension FigureMode: LabeledChoice {}
extension FigurePose: LabeledChoice {}

/// Lays children out at their full text width and wraps the overflow onto the next line.
private struct ChoiceWrap: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(in: proposal.width, subviews: subviews)
        let width = proposal.width ?? rows.map(\.width).max() ?? 0
        let height = rows.reduce(CGFloat(0)) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = rows(in: bounds.width, subviews: subviews)
        var y = bounds.minY
        var index = 0
        for row in rows {
            var x = bounds.minX
            for item in row.items {
                subviews[index].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: item.width, height: item.height)
                )
                x += item.width + spacing
                index += 1
            }
            y += row.height + spacing
        }
    }

    private struct Item {
        var width: CGFloat
        var height: CGFloat
    }

    private struct Row {
        var items: [Item] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(in proposedWidth: CGFloat?, subviews: Subviews) -> [Row] {
        let limit = (proposedWidth ?? 0) > 1 ? proposedWidth! : .greatestFiniteMagnitude
        var rows: [Row] = []
        var row = Row()
        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            let width = min(max(ideal.width, 1), limit)
            let fitted = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            let item = Item(width: width, height: max(fitted.height, 1))
            if !row.items.isEmpty, row.width + spacing + item.width > limit {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? item.width : row.width + spacing + item.width
            row.items.append(item)
            row.height = max(row.height, item.height)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
