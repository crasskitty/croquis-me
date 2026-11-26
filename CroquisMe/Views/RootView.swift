import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Croquis.updatedAt, order: .reverse) private var croquisList: [Croquis]
    @State private var selection: Croquis.ID?
    @State private var showSettings = false

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(croquisList) { croquis in
                    HStack(spacing: 12) {
                        FigurePreview(figure: croquis.figure(.front), style: croquis.style)
                            .frame(width: 44, height: 70)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(croquis.name).font(Studio.serif(.headline))
                            Text(croquis.inputSummary).font(.caption).foregroundStyle(Studio.inkSecondary)
                            Text("\(croquis.designs.count) design\(croquis.designs.count == 1 ? "" : "s")").font(.caption2).foregroundStyle(Studio.inkSecondary)
                        }
                    }
                    .tag(croquis.id)
                }
                .onDelete { offsets in
                    for index in offsets { context.delete(croquisList[index]) }
                }
            }
            .navigationTitle(AppIdentity.displayName)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New croquis", systemImage: "plus") { addCroquis() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                }
            }
            .overlay {
                if croquisList.isEmpty {
                    ContentUnavailableView {
                        Label("No croquis yet", systemImage: "figure.stand")
                    } description: {
                        Text("Make a figure from a photo of yourself, your measurements, or both. Everything stays on this iPad.")
                    } actions: {
                        Button("Make my croquis") { addCroquis() }.buttonStyle(.borderedProminent)
                    }
                }
            }
        } detail: {
            if let id = selection, let croquis = croquisList.first(where: { $0.id == id }) {
                NavigationStack { CroquisDetailView(croquis: croquis) }
                    .id(croquis.id)
            } else {
                ContentUnavailableView("Pick a croquis", systemImage: "figure.stand", description: Text("Or make a new one with +."))
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .studioScreen()
    }

    private func addCroquis() {
        let croquis = Croquis(name: croquisList.isEmpty ? "My croquis" : "Croquis \(croquisList.count + 1)")
        context.insert(croquis)
        selection = croquis.id
    }
}
