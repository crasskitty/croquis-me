import Foundation

/// fal.ai hosted open-weights models. Default: fal-ai/sdxl-controlnet-union with the OpenPose control image.
/// The safety checker is turned off (enable_safety_checker = false), which fal's API allows for this model.
struct FalGenerator: CroquisImageGenerator {
    var apiKey: String
    var model: String

    var displayName: String { "fal.ai" }
    var dataDestination: String { "fal.ai (hosted), with your API key" }

    func endpoint(for request: CroquisGenerationRequest) -> URL {
        var path = model.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if path.isEmpty { path = "fal-ai/sdxl-controlnet-union" }
        if request.photoJPEG != nil, path == "fal-ai/sdxl-controlnet-union" { path += "/image-to-image" }
        return URL(string: "https://fal.run/\(path)")!
    }

    func body(for request: CroquisGenerationRequest) -> [String: Any] {
        var body: [String: Any] = [
            "prompt": request.prompt,
            "negative_prompt": request.negativePrompt,
            "image_size": ["width": request.width, "height": request.height],
            "num_inference_steps": request.steps,
            "guidance_scale": request.guidance,
            "seed": request.seed,
            "num_images": 1,
            "enable_safety_checker": false,
            "format": "png",
            "sync_mode": true,
            "openpose_image_url": HTTP.dataURI(request.poseMapPNG, mime: "image/png"),
            "openpose_preprocess": false,
            "controlnet_conditioning_scale": 0.9
        ]
        if let photo = request.photoJPEG {
            body["image_url"] = HTTP.dataURI(photo, mime: "image/jpeg")
            body["strength"] = 0.7
        }
        return body
    }

    func generate(_ request: CroquisGenerationRequest) async throws -> CroquisGenerationResult {
        let response = try await HTTP.json(HTTP.jsonRequest(endpoint(for: request), body: body(for: request), headers: ["Authorization": "Key \(apiKey)"]))
        guard let images = response["images"] as? [[String: Any]], let url = images.first?["url"] as? String else {
            throw GeneratorError.badResponse("no image in fal.ai's answer")
        }
        let data = try await HTTP.fetchImage(url)
        let seed = response["seed"] as? Int ?? request.seed
        return CroquisGenerationResult(imageData: data, backendName: displayName, seed: seed)
    }
}
