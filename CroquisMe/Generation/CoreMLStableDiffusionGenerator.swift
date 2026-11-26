import Foundation

/// Stretch goal: on-device rendering with apple/ml-stable-diffusion (Core ML).
///
/// Not in v1 because:
/// - The converted SDXL / SD 1.5 + ControlNet model files are 2 to 7 GB, too big to ship inside the app.
///   They would be downloaded on first use (Background Assets or a manual import from Files).
/// - ControlNet OpenPose needs a separately converted ControlNet model (ml-stable-diffusion supports
///   ControlNet for SD 1.5 via `--convert-controlnet`).
/// - Needs an M-series iPad with 8 GB+ of memory and the "Increased Memory Limit" entitlement.
///
/// Plan: add the `StableDiffusion` Swift package from github.com/apple/ml-stable-diffusion, load a
/// `StableDiffusionPipeline(resourcesAt:controlNet:configuration:reduceMemory: true)`, pass the pose map as
/// `controlNetInputs`, and return the first image. Nothing would leave the iPad.
struct CoreMLStableDiffusionGenerator: CroquisImageGenerator {
    var displayName: String { "On this iPad" }
    var dataDestination: String { "Nothing leaves this iPad." }

    func generate(_ request: CroquisGenerationRequest) async throws -> CroquisGenerationResult {
        throw GeneratorError.notImplemented("On-device rendering is planned but not built yet. Use ComfyUI or AUTOMATIC1111 on your Mac for now; see the README.")
    }
}
