import Foundation

/// Talks to a ComfyUI server's HTTP API: upload the pose map, queue the workflow, poll history, download the image.
/// The workflow is an API-format JSON ("Save (API)" in ComfyUI) with placeholders the app fills in.
struct ComfyUIGenerator: CroquisImageGenerator {
    var baseURL: URL
    var authorization: String?
    var customWorkflowJSON: String
    var pollInterval: UInt64 = 1_500_000_000
    var timeout: TimeInterval = 600

    var displayName: String { "ComfyUI" }
    var dataDestination: String { GeneratorSettings.localNotice(base: baseURL.absoluteString, app: "ComfyUI") }

    static let bundledWorkflowName = "comfyui_croquis_workflow_api"

    private var headers: [String: String] {
        guard let authorization, !authorization.isEmpty else { return [:] }
        return ["Authorization": authorization]
    }

    func generate(_ request: CroquisGenerationRequest) async throws -> CroquisGenerationResult {
        let poseName = try await upload(request.poseMapPNG, filename: "croquis_pose_\(UUID().uuidString.prefix(8)).png", mime: "image/png")
        let silhouetteName = try await upload(request.silhouettePNG, filename: "croquis_silhouette_\(UUID().uuidString.prefix(8)).png", mime: "image/png")
        var photoName = silhouetteName
        if let photo = request.photoJPEG {
            photoName = try await upload(photo, filename: "croquis_photo_\(UUID().uuidString.prefix(8)).jpg", mime: "image/jpeg")
        }

        let template = try workflowTemplate()
        let workflow = try Self.fill(template: template, values: [
            "POSITIVE": request.prompt,
            "NEGATIVE": request.negativePrompt,
            "POSE_IMAGE": poseName,
            "SILHOUETTE_IMAGE": silhouetteName,
            "PHOTO_IMAGE": photoName,
            "SEED": request.seed,
            "WIDTH": request.width,
            "HEIGHT": request.height,
            "STEPS": request.steps,
            "CFG": request.guidance
        ])

        let clientID = UUID().uuidString
        let queued = try await HTTP.json(HTTP.jsonRequest(baseURL.appendingPathComponent("prompt"), body: ["prompt": workflow, "client_id": clientID], headers: headers))
        guard let promptID = queued["prompt_id"] as? String else {
            throw GeneratorError.badResponse("ComfyUI did not queue the workflow: \(queued["error"] ?? queued)")
        }

        let started = Date()
        while Date().timeIntervalSince(started) < timeout {
            try await Task.sleep(nanoseconds: pollInterval)
            let history = try await HTTP.json(HTTP.jsonRequest(baseURL.appendingPathComponent("history/\(promptID)"), method: "GET", body: nil, headers: headers))
            guard let entry = history[promptID] as? [String: Any] else { continue }
            if let status = entry["status"] as? [String: Any], (status["status_str"] as? String) == "error" {
                throw GeneratorError.badResponse("ComfyUI reported an error running the workflow. Open ComfyUI to see which node failed.")
            }
            guard let outputs = entry["outputs"] as? [String: Any] else { continue }
            for (_, output) in outputs.sorted(by: { $0.key < $1.key }) {
                guard let images = (output as? [String: Any])?["images"] as? [[String: Any]], let first = images.first,
                      let filename = first["filename"] as? String else { continue }
                var components = URLComponents(url: baseURL.appendingPathComponent("view"), resolvingAgainstBaseURL: false)!
                components.queryItems = [
                    URLQueryItem(name: "filename", value: filename),
                    URLQueryItem(name: "subfolder", value: first["subfolder"] as? String ?? ""),
                    URLQueryItem(name: "type", value: first["type"] as? String ?? "output")
                ]
                var viewRequest = URLRequest(url: components.url!)
                for (key, value) in headers { viewRequest.setValue(value, forHTTPHeaderField: key) }
                let data = try await HTTP.send(viewRequest)
                return CroquisGenerationResult(imageData: data, backendName: displayName, seed: request.seed)
            }
        }
        throw GeneratorError.timedOut
    }

    private func upload(_ data: Data, filename: String, mime: String) async throws -> String {
        let form = HTTP.multipart(fileField: "image", filename: filename, mime: mime, data: data, fields: ["overwrite": "true", "type": "input"])
        var request = URLRequest(url: baseURL.appendingPathComponent("upload/image"))
        request.httpMethod = "POST"
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        request.httpBody = form.body
        let response = try await HTTP.json(request)
        guard let name = response["name"] as? String else { throw GeneratorError.badResponse("ComfyUI did not accept the upload") }
        if let subfolder = response["subfolder"] as? String, !subfolder.isEmpty { return "\(subfolder)/\(name)" }
        return name
    }

    private func workflowTemplate() throws -> Data {
        let custom = customWorkflowJSON.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return Data(custom.utf8) }
        guard let url = Bundle.main.url(forResource: Self.bundledWorkflowName, withExtension: "json") else {
            throw GeneratorError.notConfigured("the bundled ComfyUI workflow is missing; paste one in Settings")
        }
        return try Data(contentsOf: url)
    }

    /// Replaces "{{NAME}}" placeholders anywhere in the workflow. A string that is exactly one placeholder
    /// becomes the typed value (so seeds and sizes stay numbers); placeholders inside longer text are spliced in.
    static func fill(template: Data, values: [String: Any]) throws -> [String: Any] {
        guard let root = try JSONSerialization.jsonObject(with: template) as? [String: Any] else {
            throw GeneratorError.notConfigured("the ComfyUI workflow is not an API-format JSON object")
        }
        func walk(_ node: Any) -> Any {
            if let dictionary = node as? [String: Any] { return dictionary.mapValues(walk) }
            if let array = node as? [Any] { return array.map(walk) }
            if let text = node as? String {
                for (key, value) in values where text == "{{\(key)}}" { return value }
                var result = text
                for (key, value) in values { result = result.replacingOccurrences(of: "{{\(key)}}", with: "\(value)") }
                return result
            }
            return node
        }
        return walk(root) as? [String: Any] ?? root
    }
}
