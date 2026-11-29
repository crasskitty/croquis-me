import Foundation
import SwiftData

/// One person's body: photo, measurements, and how the figure is drawn.
/// Each croquis can hold many designs drawn over it.
@Model
final class Croquis {
    var id: UUID = UUID()
    var name: String = "My croquis"
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var measurementsJSON: Data = Data()
    var landmarksJSON: Data?
    @Attribute(.externalStorage) var photoJPEG: Data?
    var modeRaw: String = FigureMode.fashion.rawValue
    var poseRaw: String = FigurePose.standing.rawValue
    /// Existing croquis have no stored sex. The default is Female.
    var sexRaw: String = FigureSex.female.rawValue
    var styleJSON: Data = Data()
    @Attribute(.externalStorage) var frontAIImage: Data?
    @Attribute(.externalStorage) var backAIImage: Data?
    @Relationship(deleteRule: .cascade, inverse: \Design.croquis) var designs: [Design] = []

    init(name: String) {
        self.id = UUID()
        self.name = name
        self.createdAt = Date()
        self.updatedAt = Date()
        self.measurementsJSON = (try? JSONEncoder().encode(BodyMeasurements())) ?? Data()
        self.styleJSON = (try? JSONEncoder().encode(CroquisStyle())) ?? Data()
    }

    var measurements: BodyMeasurements {
        get { (try? JSONDecoder().decode(BodyMeasurements.self, from: measurementsJSON)) ?? BodyMeasurements() }
        set { measurementsJSON = (try? JSONEncoder().encode(newValue)) ?? measurementsJSON; touch() }
    }

    var landmarks: PhotoLandmarks? {
        get { landmarksJSON.flatMap { try? JSONDecoder().decode(PhotoLandmarks.self, from: $0) } }
        set { landmarksJSON = newValue.flatMap { try? JSONEncoder().encode($0) }; touch() }
    }

    var style: CroquisStyle {
        get { (try? JSONDecoder().decode(CroquisStyle.self, from: styleJSON)) ?? CroquisStyle() }
        set { styleJSON = (try? JSONEncoder().encode(newValue)) ?? styleJSON; touch() }
    }

    var mode: FigureMode {
        get { FigureMode(rawValue: modeRaw) ?? .fashion }
        set { modeRaw = newValue.rawValue; touch() }
    }

    var pose: FigurePose {
        get { FigurePose(rawValue: poseRaw) ?? .standing }
        set { poseRaw = newValue.rawValue; touch() }
    }

    var sex: FigureSex {
        get { FigureSex(rawValue: sexRaw) ?? .female }
        set { sexRaw = newValue.rawValue; touch() }
    }

    var photoEstimate: PhotoEstimate? { landmarks.flatMap { PhotoEstimate(landmarks: $0) } }

    var resolved: ResolvedProportions {
        ProportionResolver.resolve(measurements: measurements, photo: photoEstimate)
    }

    func figure(_ view: FigureView) -> CroquisFigure {
        CroquisGeometry.make(proportions: resolved.proportions, mode: mode, pose: pose, view: view, sex: sex)
    }

    func aiImage(_ view: FigureView) -> Data? { view == .front ? frontAIImage : backAIImage }

    func setAIImage(_ data: Data?, for view: FigureView) {
        if view == .front { frontAIImage = data } else { backAIImage = data }
        touch()
    }

    var inputSummary: String {
        let hasPhoto = landmarksJSON != nil
        let count = measurements.filledCount
        switch (hasPhoto, count) {
        case (false, 0): return "Average figure. Add a photo or measurements."
        case (true, 0): return "From your photo"
        case (false, _): return "\(count) measurement\(count == 1 ? "" : "s")"
        case (true, _): return "Photo + \(count) measurement\(count == 1 ? "" : "s")"
        }
    }

    func touch() { updatedAt = Date() }
}

/// A garment idea drawn over a croquis with the brush engine: a layered document with a front and a back view.
@Model
final class Design {
    var id: UUID = UUID()
    var name: String = "Untitled design"
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    /// The `.croquisme` document: a ZIP with manifest.json and one PNG per layer per view.
    @Attribute(.externalStorage) var document: Data?
    @Attribute(.externalStorage) var thumbnailPNG: Data?
    var croquis: Croquis?

    init(name: String, croquis: Croquis) {
        self.id = UUID()
        self.name = name
        self.createdAt = Date()
        self.updatedAt = Date()
        self.croquis = croquis
    }
}
