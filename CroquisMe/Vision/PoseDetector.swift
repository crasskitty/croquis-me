import CoreGraphics
import CoreVideo
import Foundation
import Vision

enum PoseDetectionError: LocalizedError {
    case noPerson
    case visionFailed(String)

    var errorDescription: String? {
        switch self {
        case .noPerson:
            return "No full body was found. Stand facing the camera with your whole body in frame, head to feet, arms a little away from your sides."
        case .visionFailed(let message):
            return "The photo could not be read: \(message)"
        }
    }
}

/// Runs Apple Vision on the device. Nothing here touches the network.
enum PoseDetector {
    static let minimumConfidence: Float = 0.3

    /// `image` must already be upright (the app redraws photos upright before calling this).
    static func detect(in image: CGImage) throws -> PhotoLandmarks {
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        let poseRequest = VNDetectHumanBodyPoseRequest()
        let maskRequest = VNGeneratePersonSegmentationRequest()
        maskRequest.qualityLevel = .accurate
        maskRequest.outputPixelFormat = kCVPixelFormatType_OneComponent8
        do {
            try handler.perform([poseRequest, maskRequest])
        } catch {
            throw PoseDetectionError.visionFailed(error.localizedDescription)
        }

        guard let observation = (poseRequest.results ?? []).max(by: { $0.confidence < $1.confidence }) else {
            throw PoseDetectionError.noPerson
        }
        let names: [(BodyJoint, VNHumanBodyPoseObservation.JointName)] = [
            (.nose, .nose), (.leftEye, .leftEye), (.rightEye, .rightEye), (.leftEar, .leftEar), (.rightEar, .rightEar),
            (.neck, .neck), (.leftShoulder, .leftShoulder), (.rightShoulder, .rightShoulder),
            (.leftElbow, .leftElbow), (.rightElbow, .rightElbow), (.leftWrist, .leftWrist), (.rightWrist, .rightWrist),
            (.root, .root), (.leftHip, .leftHip), (.rightHip, .rightHip), (.leftKnee, .leftKnee), (.rightKnee, .rightKnee),
            (.leftAnkle, .leftAnkle), (.rightAnkle, .rightAnkle)
        ]
        var joints: [String: NormalizedPoint] = [:]
        for (joint, name) in names {
            guard let point = try? observation.recognizedPoint(name), point.confidence >= minimumConfidence else { continue }
            // Vision's origin is the bottom left; the app uses the top left.
            joints[joint.rawValue] = NormalizedPoint(x: Double(point.location.x), y: Double(1 - point.location.y))
        }
        guard joints[BodyJoint.leftShoulder.rawValue] != nil || joints[BodyJoint.rightShoulder.rawValue] != nil,
              joints[BodyJoint.leftAnkle.rawValue] != nil || joints[BodyJoint.rightAnkle.rawValue] != nil else {
            throw PoseDetectionError.noPerson
        }

        var landmarks = PhotoLandmarks(imageWidth: Double(image.width), imageHeight: Double(image.height), joints: joints, maskRows: [], maskTop: nil, maskBottom: nil)
        if let mask = maskRequest.results?.first?.pixelBuffer {
            let centerX = joints[BodyJoint.root.rawValue]?.x
                ?? joints[BodyJoint.neck.rawValue]?.x
                ?? 0.5
            let rows = maskRows(from: mask, centerX: centerX)
            landmarks.maskRows = rows.rows
            landmarks.maskTop = rows.top
            landmarks.maskBottom = rows.bottom
        }
        return landmarks
    }

    /// Samples the person mask row by row. For each row, keeps the run of "person" pixels
    /// that contains the body's center, so separated arms are left out.
    static func maskRows(from buffer: CVPixelBuffer, centerX: Double, samples: Int = 240) -> (rows: [MaskRow], top: Double?, bottom: Double?) {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return ([], nil, nil) }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        let threshold: UInt8 = 128
        let center = min(max(Int(centerX * Double(width)), 0), width - 1)

        var top: Int?
        var bottom: Int?
        for y in 0..<height {
            let row = bytes + y * stride
            var any = false
            var x = 0
            while x < width { if row[x] >= threshold { any = true; break }; x += 2 }
            if any {
                if top == nil { top = y }
                bottom = y
            }
        }

        var rows: [MaskRow] = []
        for sample in 0..<samples {
            let y = Int(Double(sample) / Double(samples - 1) * Double(height - 1))
            let row = bytes + y * stride
            guard row[center] >= threshold else { continue }
            var left = center, right = center
            while left > 0 && row[left - 1] >= threshold { left -= 1 }
            while right < width - 1 && row[right + 1] >= threshold { right += 1 }
            rows.append(MaskRow(y: Double(y) / Double(height), left: Double(left) / Double(width), right: Double(right + 1) / Double(width)))
        }
        return (rows, top.map { Double($0) / Double(height) }, bottom.map { Double($0 + 1) / Double(height) })
    }
}
