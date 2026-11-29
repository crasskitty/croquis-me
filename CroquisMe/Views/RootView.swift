import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Croquis.updatedAt, order: .reverse) private var croquisList: [Croquis]
    @State private var selection: Croquis.ID?
    @State private var showSettings = false
    @State private var showCreate = false
    @State private var showRename = false
    @State private var nameDraft = ""
    @State private var createFallback = "My croquis"
    @State private var renameID: UUID?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(croquisList) { croquis in
                    HStack(spacing: 12) {
                        FigurePreview(figure: croquis.figure(.front), style: croquis.style)
                            .frame(width: 44, height: 70)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(croquis.name).font(Studio.serif(.headline)).lineLimit(1)
                            Text(croquis.inputSummary).font(.caption).foregroundStyle(Studio.inkSecondary)
                            Text("\(croquis.designs.count) design\(croquis.designs.count == 1 ? "" : "s")").font(.caption2).foregroundStyle(Studio.inkSecondary)
                        }
                        Spacer(minLength: 8)
                        Button("Rename", systemImage: "pencil") { promptRename(croquis) }
                            .buttonStyle(.borderless)
                            .font(.caption)
                            .accessibilityLabel("Rename \(croquis.name)")
                    }
                    .tag(croquis.id)
                    .contextMenu {
                        Button("Rename", systemImage: "pencil") { promptRename(croquis) }
                    }
                }
                .onDelete { offsets in
                    for index in offsets { context.delete(croquisList[index]) }
                }
            }
            .navigationTitle(AppIdentity.displayName)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New croquis", systemImage: "plus") { promptCreate() }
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
                        Button("Make my croquis") { promptCreate() }.buttonStyle(.borderedProminent)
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
        .alert("Name this croquis", isPresented: $showCreate) {
            TextField("Croquis name", text: $nameDraft)
            Button("Create") { createCroquis() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can change this later from the list or the croquis page.")
        }
        .alert("Rename croquis", isPresented: $showRename) {
            TextField("Croquis name", text: $nameDraft)
            Button("Save") { saveRename() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The name is shown in the list and on the croquis page.")
        }
        .studioScreen()
    }

    private func suggestedName() -> String {
        croquisList.isEmpty ? "My croquis" : "Croquis \(croquisList.count + 1)"
    }

    private func promptCreate() {
        let suggestion = suggestedName()
        createFallback = suggestion
        nameDraft = suggestion
        showCreate = true
    }

    private func createCroquis() {
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let croquis = Croquis(name: trimmed.isEmpty ? createFallback : trimmed)
        context.insert(croquis)
        selection = croquis.id
    }

    private func promptRename(_ croquis: Croquis) {
        renameID = croquis.id
        nameDraft = croquis.name
        showRename = true
    }

    private func saveRename() {
        guard let renameID, let croquis = croquisList.first(where: { $0.id == renameID }) else { return }
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        croquis.name = trimmed
        croquis.touch()
    }
}
