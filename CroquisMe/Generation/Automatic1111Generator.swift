import Foundation

/// AUTOMATIC1111 or Forge WebUI started with --api. Uses /sdapi/v1/img2img with ControlNet OpenPose.
/// The init image is the croquis silhouette, or the photo when the person chose to send it.
struct Automatic1111Generator: CroquisImageGenerator {
    var baseURL: URL
    var authorization: String?
    var controlNetModel: String
    var checkpoint: String

    var displayName: String { "AUTOMATIC1111 / Forge" }
    var dataDestination: String { GeneratorSettings.localNotice(base: baseURL.absoluteString, app: "AUTOMATIC1111 / Forge") }

    func body(for request: CroquisGenerationRequest) -> [String: Any] {
        let pose = request.poseMapPNG.base64EncodedString()
        let initImage = (request.photoJPEG ?? request.silhouettePNG).base64EncodedString()
        var body: [String: Any] = [
            "prompt": request.prompt,
            "negative_prompt": request.negativePrompt,
            "init_images": [initImage],
            "denoising_strength": request.photoJPEG == nil ? 0.88 : 0.62,
            "width": request.width,
            "height": request.height,
            "steps": request.steps,
            "cfg_scale": request.guidance,
            "seed": request.seed,
            "sampler_name": "DPM++ 2M Karras",
            "batch_size": 1,
            "n_iter": 1,
            "alwayson_scripts": [
                "controlnet": [
                    "args": [[
                        "enabled": true,
                        "image": pose,
                        "input_image": pose,
                        "module": "none",
                        "model": controlNetModel,
                        "weight": 1.0,
                        "resize_mode": "Crop and Resize",
                        "control_mode": "Balanced",
                        "pixel_perfect": true
                    ]]
                ]
            ]
        ]
        if !checkpoint.trimmingCharacters(in: .whitespaces).isEmpty {
            body["override_settings"] = ["sd_model_checkpoint": checkpoint]
        }
        return body
    }

    func generate(_ request: CroquisGenerationRequest) async throws -> CroquisGenerationResult {
        var headers: [String: String] = [:]
        if let authorization, !authorization.isEmpty {
            // Accepts either a full header value or "user:password" from --api-auth.
            headers["Authorization"] = authorization.contains(" ") ? authorization : "Basic \(Data(authorization.utf8).base64EncodedString())"
        }
        let response = try await HTTP.json(HTTP.jsonRequest(baseURL.appendingPathComponent("sdapi/v1/img2img"), body: body(for: request), headers: headers))
        // ControlNet appends its detected map after the result, so the first image is the render.
        guard let first = (response["images"] as? [String])?.first, let data = Data(base64Encoded: first) else {
            throw GeneratorError.badResponse("no image in the answer")
        }
        return CroquisGenerationResult(imageData: data, backendName: displayName, seed: request.seed)
    }
}
