import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(UnitPreference.key) private var unitRaw = LengthUnit.inches.rawValue
    @State private var settings = GeneratorSettings.load()
    @State private var secret = ""
    @State private var secretSaved = false
    @State private var confirmEnable = false
    @State private var testResult: String?
    @State private var testing = false
    private let keychain = KeychainStore()

    var body: some View {
        NavigationStack {
            Form {
                Section("Units") {
                    Picker("Measurements", selection: $unitRaw) {
                        ForEach(LengthUnit.allCases) { Text($0.displayName).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Toggle("AI rendering", isOn: Binding(get: { settings.enabled }, set: { on in
                        if on { confirmEnable = true } else { settings.enabled = false }
                    }))
                } header: {
                    Text("AI croquis rendering (optional)")
                } footer: {
                    Text("Off by default. Your croquis always works without it. When on, the app can send a pose map of your figure (and your photo, only if you allow it) to an open-source image model you choose, to paint a polished fashion-illustration croquis.")
                }

                if settings.enabled {
                    Section("Where to render") {
                        Picker("Service", selection: $settings.backend) {
                            ForEach(GeneratorBackend.allCases) { Text($0.label).tag($0) }
                        }
                        Text(settings.destinationNotice).font(.caption).foregroundStyle(settings.backend.isSelfHosted && !GeneratorSettings.isLocalHost(settings.backend == .comfyUI ? settings.comfyBaseURL : settings.a1111BaseURL) ? Studio.madder : Studio.inkSecondary)
                    }
                    backendSection
                    Section {
                        Toggle("Send my photo too", isOn: $settings.sendPhoto)
                        TextField("Describe the figure (always adult)", text: $settings.subject)
                    } header: { Text("What is sent") } footer: {
                        Text("Off: only a stick-figure pose map and a plain silhouette of your croquis are sent. On: your body photo is also sent, which helps likeness but means the photo leaves this iPad for the service above.")
                    }
                    Section("Quality") {
                        Stepper("Steps: \(settings.steps)", value: $settings.steps, in: 8...80)
                        HStack { Text("Guidance \(String(format: "%.1f", settings.guidance))"); Slider(value: $settings.guidance, in: 1...12) }
                        Stepper("Width: \(settings.width)", value: $settings.width, in: 512...1536, step: 64)
                        Stepper("Height: \(settings.height)", value: $settings.height, in: 512...2048, step: 64)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { settings.save(); dismiss() } } }
            .onChange(of: settings) { _, new in new.save() }
            .onChange(of: settings.backend) { _, _ in loadSecret() }
            .onAppear(perform: loadSecret)
            .alert("Turn on AI rendering?", isPresented: $confirmEnable) {
                Button("Turn on") { settings.enabled = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Images are made by the service you choose below. With ComfyUI or AUTOMATIC1111 on your own Mac, nothing leaves your home network. With fal.ai or Replicate, your pose map (and your photo if you allow it) is uploaded to that company with your own key. Nothing is sent until you tap Generate.")
            }
        }
    }

    @ViewBuilder
    private var backendSection: some View {
        switch settings.backend {
        case .comfyUI:
            Section {
                TextField("Server address", text: $settings.comfyBaseURL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                secretField("Authorization header (optional)")
                VStack(alignment: .leading) {
                    Text("Custom workflow (API format, optional)").font(.caption)
                    TextEditor(text: $settings.comfyWorkflowJSON).frame(height: 120).font(.system(.caption, design: .monospaced))
                }
                testButton
            } header: { Text("ComfyUI") } footer: {
                Text("Start ComfyUI with --listen so the iPad can reach it, e.g. http://your-mac.local:8188. Leave the workflow empty to use the bundled SDXL + OpenPose ControlNet workflow. Placeholders: {{POSITIVE}}, {{NEGATIVE}}, {{POSE_IMAGE}}, {{SILHOUETTE_IMAGE}}, {{PHOTO_IMAGE}}, {{SEED}}, {{WIDTH}}, {{HEIGHT}}, {{STEPS}}, {{CFG}}.")
            }
        case .automatic1111:
            Section {
                TextField("Server address", text: $settings.a1111BaseURL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("ControlNet model", text: $settings.a1111ControlNetModel).textInputAutocapitalization(.never)
                TextField("Checkpoint (optional)", text: $settings.a1111Checkpoint).textInputAutocapitalization(.never)
                secretField("user:password from --api-auth (optional)")
                testButton
            } header: { Text("AUTOMATIC1111 / Forge") } footer: {
                Text("Start the WebUI with --api --listen and the ControlNet extension (Forge has it built in).")
            }
        case .fal:
            Section {
                TextField("Model", text: $settings.falModel).textInputAutocapitalization(.never).autocorrectionDisabled()
                secretField("fal.ai API key")
            } header: { Text("fal.ai") } footer: {
                Text("Default fal-ai/sdxl-controlnet-union, with the safety checker turned off. Your key is kept in this iPad's Keychain.")
            }
        case .replicate:
            Section {
                TextField("Model (owner/name)", text: $settings.replicateModel).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Version id (optional)", text: $settings.replicateVersion).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Image input name", text: $settings.replicateImageKey).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Extra inputs (JSON)", text: $settings.replicateExtraInputJSON).textInputAutocapitalization(.never).autocorrectionDisabled()
                secretField("Replicate API token")
            } header: { Text("Replicate") } footer: {
                Text("Pick an open-weights ControlNet OpenPose model. disable_safety_checker is sent as true. Your token is kept in this iPad's Keychain.")
            }
        case .coreML:
            Section {
                Text("On-device rendering with Core ML Stable Diffusion is planned. It needs a multi-gigabyte model download and an M-series iPad, so it is not in this version.")
                    .foregroundStyle(Studio.inkSecondary)
            }
        }
    }

    private func secretField(_ title: String) -> some View {
        HStack {
            SecureField(title, text: $secret).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(secretSaved ? "Saved" : "Save") {
                keychain.save(secret, account: settings.backend.keychainAccount)
                secretSaved = true
            }
            .disabled(secretSaved)
        }
        .onChange(of: secret) { _, _ in secretSaved = false }
    }

    private var testButton: some View {
        HStack {
            Button("Test connection") { Task { await test() } }.disabled(testing)
            if testing { ProgressView() }
            if let testResult { Text(testResult).font(.caption).foregroundStyle(Studio.inkSecondary) }
        }
    }

    private func loadSecret() {
        secret = keychain.read(account: settings.backend.keychainAccount) ?? ""
        secretSaved = !secret.isEmpty
    }

    @MainActor
    private func test() async {
        testing = true
        defer { testing = false }
        let base = settings.backend == .comfyUI ? settings.comfyBaseURL : settings.a1111BaseURL
        let path = settings.backend == .comfyUI ? "system_stats" : "sdapi/v1/options"
        guard let url = URL(string: base)?.appendingPathComponent(path) else { testResult = "That address is not valid."; return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        if let auth = keychain.read(account: settings.backend.keychainAccount), !auth.isEmpty {
            request.setValue(auth.contains(" ") ? auth : "Basic \(Data(auth.utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        }
        do {
            _ = try await HTTP.send(request)
            testResult = "Connected."
        } catch {
            testResult = error.localizedDescription
        }
    }
}
