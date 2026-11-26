import SwiftUI

/// Renders a polished croquis with the configured open-source image model, front and/or back.
struct GenerateSheet: View {
    @Bindable var croquis: Croquis
    @Environment(\.dismiss) private var dismiss
    @State private var settings = GeneratorSettings.load()
    @State private var style: IllustrationStyle = .markerSketch
    @State private var coverage: FigureCoverage = .bodysuit
    @State private var extra = ""
    @State private var views: Set<FigureView> = [.front, .back]
    @State private var includePhoto = false
    @State private var seed = Int.random(in: 1...999_999)
    @State private var running = false
    @State private var results: [FigureView: Data] = [:]
    @State private var error: String?
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            Form {
                if !settings.enabled {
                    Section {
                        Text("AI rendering is off. Your vector croquis works without it.")
                        Button("Open Settings") { showSettings = true }
                    }
                } else {
                    Section {
                        Label(settings.destinationNotice, systemImage: settings.backend.isSelfHosted ? "lock.shield" : "icloud.and.arrow.up")
                            .font(.callout)
                    } header: { Text("Before you generate") }

                    Section("Views") {
                        Toggle("Front", isOn: binding(.front))
                        Toggle("Back", isOn: binding(.back))
                    }
                    Section("Look") {
                        Picker("Style", selection: $style) { ForEach(IllustrationStyle.allCases) { Text($0.label).tag($0) } }
                        Picker("Figure", selection: $coverage) { ForEach(FigureCoverage.allCases) { Text($0.label).tag($0) } }
                        TextField("Extra prompt (optional)", text: $extra)
                        Stepper("Seed \(seed)", value: $seed, in: 1...999_999)
                    }
                    if croquis.photoJPEG != nil && settings.sendPhoto {
                        Section {
                            Toggle("Include my photo this time", isOn: $includePhoto)
                        } footer: {
                            Text("Your photo will go to the service named above.")
                        }
                    }
                    Section {
                        Button(running ? "Generating…" : "Generate") { Task { await generate() } }
                            .disabled(running || views.isEmpty)
                        if running { ProgressView() }
                        if let error { Text(error).foregroundStyle(Studio.madder).font(.callout) }
                    }
                    if !results.isEmpty {
                        Section("Results") {
                            HStack {
                                ForEach(FigureView.allCases) { view in
                                    if let data = results[view], let image = UIImage(data: data) {
                                        VStack {
                                            Image(uiImage: image).resizable().scaledToFit().frame(height: 300)
                                            Text(view.label).font(.caption)
                                        }
                                    }
                                }
                            }
                            Button("Use as croquis underlay") {
                                for (view, data) in results { croquis.setAIImage(data, for: view) }
                                dismiss()
                            }
                            .buttonStyle(MadderButtonStyle())
                        }
                    }
                    if croquis.frontAIImage != nil || croquis.backAIImage != nil {
                        Section {
                            Button("Remove saved AI images", role: .destructive) {
                                croquis.setAIImage(nil, for: .front)
                                croquis.setAIImage(nil, for: .back)
                            }
                        }
                    }
                }
            }
            .navigationTitle("AI rendering")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .sheet(isPresented: $showSettings, onDismiss: { settings = GeneratorSettings.load() }) { SettingsView() }
        }
    }

    private func binding(_ view: FigureView) -> Binding<Bool> {
        Binding(get: { views.contains(view) }, set: { on in if on { views.insert(view) } else { views.remove(view) } })
    }

    @MainActor
    private func generate() async {
        running = true
        error = nil
        defer { running = false }
        do {
            let generator = try GeneratorFactory.make(settings: settings)
            let proportions = croquis.resolved.proportions
            let size = CGSize(width: settings.width, height: settings.height)
            for view in FigureView.allCases where views.contains(view) {
                let figure = croquis.figure(view)
                let request = CroquisGenerationRequest(
                    view: view, pose: croquis.pose, mode: croquis.mode,
                    prompt: PromptBuilder.positive(view: view, pose: croquis.pose, mode: croquis.mode, proportions: proportions, style: style, coverage: coverage, subject: settings.subject, extra: extra),
                    negativePrompt: PromptBuilder.negative,
                    seed: seed, width: settings.width, height: settings.height, steps: settings.steps, guidance: settings.guidance,
                    poseMapPNG: BitmapExport.poseMapPNG(figure, size: size) ?? Data(),
                    silhouettePNG: BitmapExport.silhouettePNG(figure, size: size) ?? Data(),
                    openPoseJSON: (try? JSONSerialization.data(withJSONObject: PoseMapRenderer.openPoseJSON(figure, size: size))) ?? Data(),
                    photoJPEG: (includePhoto && settings.sendPhoto && view == .front) ? croquis.photoJPEG : nil)
                let result = try await generator.generate(request)
                results[view] = result.imageData
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
