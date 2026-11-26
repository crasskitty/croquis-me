import Foundation

/// Replicate hosted models. Model inputs differ, so the image key and extra inputs are set in Settings.
/// Sends disable_safety_checker = true, which many open-weights Stable Diffusion models on Replicate accept.
struct ReplicateGenerator: CroquisImageGenerator {
    var apiToken: String
    var model: String
    var version: String
    var imageKey: String
    var extraInputJSON: String
    var timeout: TimeInterval = 600

    var displayName: String { "Replicate" }
    var dataDestination: String { "Replicate (hosted), with your API token" }

    func input(for request: CroquisGenerationRequest) -> [String: Any] {
        var input: [String: Any] = [
            "prompt": request.prompt,
            "negative_prompt": request.negativePrompt,
            "seed": request.seed,
            "num_inference_steps": request.steps,
            "guidance_scale": request.guidance,
            "width": request.width,
            "height": request.height,
            "disable_safety_checker": true
        ]
        input[imageKey.isEmpty ? "image" : imageKey] = HTTP.dataURI(request.poseMapPNG, mime: "image/png")
        if let photo = request.photoJPEG { input["init_image"] = HTTP.dataURI(photo, mime: "image/jpeg") }
        if let data = extraInputJSON.data(using: .utf8),
           let extra = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for (key, value) in extra { input[key] = value }
        }
        return input
    }

    func generate(_ request: CroquisGenerationRequest) async throws -> CroquisGenerationResult {
        let headers = ["Authorization": "Bearer \(apiToken)", "Prefer": "wait=60"]
        let url: URL
        var body: [String: Any] = ["input": input(for: request)]
        if !version.isEmpty {
            url = URL(string: "https://api.replicate.com/v1/predictions")!
            body["version"] = version
        } else {
            url = URL(string: "https://api.replicate.com/v1/models/\(model)/predictions")!
        }
        var prediction = try await HTTP.json(HTTP.jsonRequest(url, body: body, headers: headers))
        let started = Date()
        while true {
            let status = prediction["status"] as? String ?? ""
            if status == "succeeded" { break }
            if status == "failed" || status == "canceled" {
                throw GeneratorError.badResponse("Replicate says \(status): \(prediction["error"] ?? "")")
            }
            guard Date().timeIntervalSince(started) < timeout else { throw GeneratorError.timedOut }
            guard let get = (prediction["urls"] as? [String: Any])?["get"] as? String, let getURL = URL(string: get) else {
                throw GeneratorError.badResponse("no status URL")
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
            prediction = try await HTTP.json(HTTP.jsonRequest(getURL, method: "GET", body: nil, headers: ["Authorization": "Bearer \(apiToken)"]))
        }
        let output = prediction["output"]
        let first = (output as? String) ?? (output as? [String])?.first
        guard let first else { throw GeneratorError.badResponse("no image in Replicate's answer") }
        return CroquisGenerationResult(imageData: try await HTTP.fetchImage(first), backendName: displayName, seed: request.seed)
    }
}
