import Foundation

/// Everything a backend gets. Built from the vector croquis, so the AI image follows the same proportions and pose.
struct CroquisGenerationRequest {
    var view: FigureView
    var pose: FigurePose
    var mode: FigureMode
    var prompt: String
    var negativePrompt: String
    var seed: Int
    var width: Int
    var height: Int
    var steps: Int
    var guidance: Double
    /// OpenPose-style skeleton image, black background (PNG).
    var poseMapPNG: Data
    /// Black figure on white (PNG). Used as the init image. The person's photo is never sent.
    var silhouettePNG: Data
    /// OpenPose keypoints JSON, for servers that take keypoints instead of an image.
    var openPoseJSON: Data
}

struct CroquisGenerationResult {
    var imageData: Data
    var backendName: String
    var seed: Int
}

/// A pluggable renderer for a polished croquis illustration.
/// The vector croquis never depends on one of these; it is an optional extra.
protocol CroquisImageGenerator {
    var displayName: String { get }
    /// Plain words for the notice shown before anything is sent.
    var dataDestination: String { get }
    func generate(_ request: CroquisGenerationRequest) async throws -> CroquisGenerationResult
}

enum GeneratorError: LocalizedError {
    case disabled
    case notConfigured(String)
    case missingAPIKey(String)
    case http(Int, String)
    case badResponse(String)
    case timedOut
    case notImplemented(String)

    var errorDescription: String? {
        switch self {
        case .disabled: return "AI rendering is off. Turn it on in Settings."
        case .notConfigured(let what): return "AI rendering is not set up yet: \(what)."
        case .missingAPIKey(let provider): return "Add your \(provider) API key in Settings. It is stored in the iPad's Keychain."
        case .http(let code, let body): return "The server answered \(code). \(body.prefix(300))"
        case .badResponse(let detail): return "The server's answer could not be read: \(detail)"
        case .timedOut: return "The server took too long. Check that it is running and try again."
        case .notImplemented(let detail): return detail
        }
    }
}

enum GeneratorBackend: String, Codable, CaseIterable, Identifiable {
    case comfyUI
    case automatic1111
    case fal
    case replicate
    case coreML

    var id: String { rawValue }

    var label: String {
        switch self {
        case .comfyUI: return "ComfyUI (your Mac or server)"
        case .automatic1111: return "AUTOMATIC1111 / Forge (your Mac or server)"
        case .fal: return "fal.ai (hosted open weights)"
        case .replicate: return "Replicate (hosted open weights)"
        case .coreML: return "On this iPad (Core ML, coming later)"
        }
    }

    var isSelfHosted: Bool { self == .comfyUI || self == .automatic1111 }
    var needsAPIKey: Bool { self == .fal || self == .replicate }

    var keychainAccount: String {
        switch self {
        case .comfyUI, .automatic1111: return "local.authorization"
        case .fal: return "fal.apiKey"
        case .replicate: return "replicate.apiToken"
        case .coreML: return "coreml.none"
        }
    }
}

/// Non-secret settings, stored in UserDefaults. Keys live in the Keychain, never here.
struct GeneratorSettings: Codable, Equatable {
    var enabled = false
    var backend: GeneratorBackend = .comfyUI
    /// Older settings may still contain this. It is cleared on load, and the photo is never uploaded.
    var sendPhoto = false
    var subject = "adult woman"
    var comfyBaseURL = "http://127.0.0.1:8188"
    var comfyWorkflowJSON = ""
    var a1111BaseURL = "http://127.0.0.1:7860"
    var a1111ControlNetModel = "thibaud_xl_openpose [c7b9cadd]"
    var a1111Checkpoint = ""
    var falModel = "fal-ai/sdxl-controlnet-union"
    var replicateModel = ""
    var replicateVersion = ""
    var replicateImageKey = "image"
    var replicateExtraInputJSON = "{}"
    var steps = 30
    var guidance = 6.5
    var width = 832
    var height = 1216

    static let defaultsKey = "generatorSettings.v1"

    static func load(from defaults: UserDefaults = .standard) -> GeneratorSettings {
        guard let data = defaults.data(forKey: defaultsKey),
              var settings = try? JSONDecoder().decode(GeneratorSettings.self, from: data) else { return GeneratorSettings() }
        settings.sendPhoto = false
        return settings
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }

    /// Where the pose map goes, in plain words, for the notice. The person's photo is not uploaded.
    var destinationNotice: String {
        switch backend {
        case .comfyUI: return Self.localNotice(base: comfyBaseURL, app: "ComfyUI")
        case .automatic1111: return Self.localNotice(base: a1111BaseURL, app: "AUTOMATIC1111 / Forge")
        case .fal: return "Your pose map and silhouette will be uploaded to fal.ai, a hosted service, using your own API key. fal.ai's own terms and retention apply. Your photo is not uploaded."
        case .replicate: return "Your pose map and silhouette will be uploaded to Replicate, a hosted service, using your own API token. Replicate's own terms and retention apply. Your photo is not uploaded."
        case .coreML: return "Everything stays on this iPad."
        }
    }

    static func isLocalHost(_ base: String) -> Bool {
        guard let host = URL(string: base)?.host?.lowercased() else { return false }
        if host == "localhost" || host == "127.0.0.1" || host == "::1" || host.hasSuffix(".local") { return true }
        if host.hasPrefix("10.") || host.hasPrefix("192.168.") { return true }
        if host.hasPrefix("172.") {
            let second = host.split(separator: ".").dropFirst().first.flatMap { Int($0) } ?? 0
            return (16...31).contains(second)
        }
        // Tailscale addresses.
        if host.hasPrefix("100.") || host.hasSuffix(".ts.net") { return true }
        return false
    }

    static func localNotice(base: String, app: String) -> String {
        if isLocalHost(base) {
            return "Your pose map and silhouette go only to \(app) at \(base), on your own Mac or home network. Nothing goes to a company's servers, and your photo is not uploaded."
        }
        return "\(base) does not look like your own Mac or home network. Your pose map and silhouette will go to that server over the internet. Only use a server you control. Your photo is not uploaded."
    }
}

enum GeneratorFactory {
    static func make(settings: GeneratorSettings, keychain: KeychainStore = KeychainStore()) throws -> CroquisImageGenerator {
        guard settings.enabled else { throw GeneratorError.disabled }
        let secret = keychain.read(account: settings.backend.keychainAccount)
        switch settings.backend {
        case .comfyUI:
            guard let url = URL(string: settings.comfyBaseURL), url.scheme != nil else { throw GeneratorError.notConfigured("the ComfyUI address") }
            return ComfyUIGenerator(baseURL: url, authorization: secret, customWorkflowJSON: settings.comfyWorkflowJSON)
        case .automatic1111:
            guard let url = URL(string: settings.a1111BaseURL), url.scheme != nil else { throw GeneratorError.notConfigured("the AUTOMATIC1111 / Forge address") }
            return Automatic1111Generator(baseURL: url, authorization: secret, controlNetModel: settings.a1111ControlNetModel, checkpoint: settings.a1111Checkpoint)
        case .fal:
            guard let secret, !secret.isEmpty else { throw GeneratorError.missingAPIKey("fal.ai") }
            return FalGenerator(apiKey: secret, model: settings.falModel)
        case .replicate:
            guard let secret, !secret.isEmpty else { throw GeneratorError.missingAPIKey("Replicate") }
            guard !settings.replicateModel.isEmpty || !settings.replicateVersion.isEmpty else { throw GeneratorError.notConfigured("a Replicate model or version") }
            return ReplicateGenerator(apiToken: secret, model: settings.replicateModel, version: settings.replicateVersion, imageKey: settings.replicateImageKey, extraInputJSON: settings.replicateExtraInputJSON)
        case .coreML:
            return CoreMLStableDiffusionGenerator()
        }
    }
}
