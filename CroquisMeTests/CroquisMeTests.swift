import CoreGraphics
import Metal
import XCTest
@testable import CroquisMe

/// The same checks as Scripts/LogicCheck, run inside the iPad simulator with Xcode (Cmd-U).
final class CroquisLogicTests: XCTestCase {
    private var sampleMeasurements: BodyMeasurements {
        var m = BodyMeasurements()
        m.height = 66; m.bust = 36; m.waist = 28; m.fullHip = 40; m.inseam = 30
        return m
    }

    func testUnits() {
        XCTAssertEqual(LengthUnit.centimeters.fromInches(10), 25.4, accuracy: 1e-9)
        XCTAssertEqual(LengthUnit.inches.parse("34 1/2") ?? 0, 34.5, accuracy: 1e-9)
        XCTAssertEqual(LengthUnit.centimeters.parse("88,9") ?? 0, 35, accuracy: 1e-9)
    }

    func testMeasurementsOverridePhoto() {
        let photo = PhotoEstimate(values: [.waistWidth: 0.5, .shoulderWidth: 0.25], notes: [])
        let r = ProportionResolver.resolve(measurements: sampleMeasurements, photo: photo)
        XCTAssertEqual(r.sources[.waistWidth], .measurement)
        XCTAssertEqual(r.sources[.shoulderWidth], .average)
        XCTAssertEqual(r.proportions[.shoulderWidth], BodyProportions.average[.shoulderWidth], accuracy: 1e-9)
        XCTAssertEqual(r.sources[.calfWidth], .average)
        XCTAssertEqual(r.proportions[.crotch], 36.0 / 66.0, accuracy: 1e-9)
        XCTAssertNotEqual(r.proportions[.waistWidth], 0.5, accuracy: 0.05)
    }

    func testBustAndHipFollowCircumference() {
        func body(bust: Double, hip: Double) -> BodyMeasurements {
            var measurements = BodyMeasurements()
            measurements.height = 66
            measurements.bust = bust
            measurements.fullHip = hip
            return measurements
        }
        let narrow = ProportionResolver.resolve(measurements: body(bust: 34, hip: 36), photo: nil)
        let full = ProportionResolver.resolve(measurements: body(bust: 44, hip: 48), photo: nil)
        XCTAssertEqual(full.proportions[.bustWidth] / narrow.proportions[.bustWidth], 44.0 / 34.0, accuracy: 0.02)
        XCTAssertEqual(full.proportions[.hipWidth] / narrow.proportions[.hipWidth], 48.0 / 36.0, accuracy: 0.02)
        func drawn(_ proportions: BodyProportions, _ key: ProportionKey) -> CGFloat {
            let figure = CroquisGeometry.make(proportions: proportions, mode: .trueToBody, pose: .standing, view: .front)
            return CroquisGeometry.width(of: figure.body, atY: figure.levels[key] ?? 0)
        }
        XCTAssertEqual(
            drawn(full.proportions, .bustLine) / drawn(narrow.proportions, .bustLine),
            44.0 / 34.0,
            accuracy: 0.04
        )
        XCTAssertEqual(
            drawn(full.proportions, .hipLine) / drawn(narrow.proportions, .hipLine),
            48.0 / 36.0,
            accuracy: 0.04
        )
    }

    func testFemaleAndMaleCurves() {
        var measurements = BodyMeasurements()
        measurements.height = 66
        measurements.bust = 38
        measurements.fullHip = 42
        let proportions = ProportionResolver.resolve(measurements: measurements, photo: nil).proportions
        let female = CroquisGeometry.make(proportions: proportions, mode: .trueToBody, pose: .standing, view: .front, sex: .female)
        let male = CroquisGeometry.make(proportions: proportions, mode: .trueToBody, pose: .standing, view: .front, sex: .male)
        let femaleBack = CroquisGeometry.make(proportions: proportions, mode: .trueToBody, pose: .standing, view: .back, sex: .female)
        let maleBack = CroquisGeometry.make(proportions: proportions, mode: .trueToBody, pose: .standing, view: .back, sex: .male)
        XCTAssertEqual(female.formLines.filter { $0.role == "underbust" }.count, 2)
        XCTAssertEqual(male.formLines.filter { $0.role == "underbust" }.count, 0)
        XCTAssertEqual(female.formLines.filter { $0.role == "crotch" }.count, 1)
        XCTAssertEqual(male.formLines.filter { $0.role == "crotch" }.count, 1)
        XCTAssertEqual(femaleBack.formLines.filter { $0.role == "glute" }.count, 2)
        XCTAssertEqual(maleBack.formLines.filter { $0.role == "glute" }.count, 2)
        XCTAssertEqual(femaleBack.formLines.filter { $0.role == "crotch" }.count, 1)
        let femaleBust = CroquisGeometry.width(of: female.body, atY: female.levels[.bustLine] ?? 0)
        let maleBust = CroquisGeometry.width(of: male.body, atY: male.levels[.bustLine] ?? 0)
        XCTAssertEqual(femaleBust, maleBust, accuracy: 0.5)
    }

    func testFrontAndBackStayInSync() {
        let r = ProportionResolver.resolve(measurements: sampleMeasurements, photo: nil)
        for mode in FigureMode.allCases {
            for pose in FigurePose.allCases {
                let front = CroquisGeometry.make(proportions: r.proportions, mode: mode, pose: pose, view: .front)
                let back = CroquisGeometry.make(proportions: r.proportions, mode: mode, pose: pose, view: .back)
                XCTAssertEqual(front.bounds.width, back.bounds.width, accuracy: 0.5)
                XCTAssertEqual(front.bounds.height, back.bounds.height, accuracy: 0.5)
                XCTAssertEqual(front.bounds.midX, -back.bounds.midX, accuracy: 0.5)
                XCTAssertLessThanOrEqual(front.bounds.maxY, 1001)
                XCTAssertNil(back.keypoints[.nose])
            }
        }
        XCTAssertEqual(CroquisGeometry.figureProportions(r.proportions, mode: .fashion).headsTall, 9, accuracy: 0.01)
    }

    func testZipAndCRC() throws {
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF4_3926)
        let zip = try ZipArchive(data: ZipArchive.write([("a.txt", Data("hello".utf8)), ("dir/b.bin", Data([1, 2, 3]))]))
        XCTAssertEqual(zip.entries.count, 2)
        XCTAssertEqual(try zip.contents(of: "dir/b.bin"), Data([1, 2, 3]))
    }

    func testBrushJSONRoundTrip() throws {
        let back = try XCTUnwrap(try Brush.importJSON(try BrushPresets.pencil.exportJSON()).first)
        XCTAssertEqual(back.name, "Sketch Pencil")
        XCTAssertNotEqual(back.id, BrushPresets.pencil.id)
    }

    func testStrokeTapersAndIsDeterministic() {
        func run() -> [Stamp] {
            var engine = StrokeEngine(brush: BrushPresets.fineliner, seed: 42)
            for i in 0..<60 {
                engine.add(StrokeSample(point: CGPoint(x: 100 + Double(i) * 5, y: 200), pressure: 0.5 + Double(i) / 120,
                                        altitude: .pi / 2, azimuth: 0, time: Double(i) * 0.008))
            }
            engine.finish()
            return engine.stamps
        }
        let stamps = run()
        XCTAssertGreaterThan(stamps.count, 50)
        XCTAssertLessThan(stamps.first!.size, stamps[stamps.count / 2].size)
        XCTAssertLessThan(stamps.last!.size, stamps[stamps.count / 2].size)
        XCTAssertEqual(stamps, run())
    }

    func testSwatchesImport() throws {
        let json = #"[{"name":"Neons","swatches":[{"hue":0.9,"saturation":0.8,"brightness":1,"alpha":1},null]}]"#
        let palettes = try SwatchesImporter.palettes(from: ZipArchive.write([("Swatches.json", Data(json.utf8))]), fallbackName: "x")
        XCTAssertEqual(palettes.first?.name, "Neons")
        XCTAssertEqual(palettes.first?.colors.count, 1)
    }

    func testDocumentRoundTrip() throws {
        var doc = StudioDocument.empty()
        let first = doc.manifest.front.layers[0].id
        doc.layerPNGs[StudioDocument.key(.front, first)] = BrushShapes.roundTipPNG(hardness: 0.5)
        let decoded = try StudioDocument.decode(try doc.encoded())
        XCTAssertEqual(decoded.manifest.front.layers.count, 3)
        XCTAssertEqual(decoded.layerPNGs.count, 1)
    }

    func testPromptAlwaysSaysAdult() {
        let r = ProportionResolver.resolve(measurements: sampleMeasurements, photo: nil)
        let prompt = PromptBuilder.positive(view: .back, pose: .walking, mode: .fashion, proportions: r.proportions,
                                            style: .cleanLineArt, coverage: .bodysuit, subject: "woman", extra: "")
        XCTAssertTrue(prompt.contains("adult woman"))
    }

    func testAIRenderingIsOffByDefault() {
        XCTAssertFalse(GeneratorSettings().enabled)
    }

    func testBundledWorkflowFills() throws {
        let url = try XCTUnwrap(Bundle(for: CroquisLogicTests.self).url(forResource: "comfyui_croquis_workflow_api", withExtension: "json")
            ?? Bundle.main.url(forResource: "comfyui_croquis_workflow_api", withExtension: "json"))
        let filled = try ComfyUIGenerator.fill(template: try Data(contentsOf: url), values: [
            "SEED": 1, "WIDTH": 832, "HEIGHT": 1216, "STEPS": 30, "CFG": 6.5, "POSITIVE": "p", "NEGATIVE": "n", "POSE_IMAGE": "x.png"
        ])
        let latent = (filled["7"] as? [String: Any])?["inputs"] as? [String: Any]
        XCTAssertEqual(latent?["width"] as? Int, 832)
    }

    func testMetalStrokeAndUndo() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal device") }
        let canvas = try XCTUnwrap(MetalCanvas(width: 512, height: 512, drawablePixelFormat: .bgra8Unorm, device: device))
        let layer = LayerInfo(name: "Ink")
        canvas.ensureLayer(layer.id)
        var stroke = StrokeEngine(brush: BrushPresets.technicalPen, sizeScale: 4, seed: 3)
        for i in 0..<40 {
            stroke.add(StrokeSample(point: CGPoint(x: 50 + Double(i) * 10, y: 256), pressure: 1, altitude: .pi / 2, azimuth: 0, time: Double(i) * 0.01))
        }
        stroke.finish()
        canvas.beginStroke(.init(layerID: layer.id, brush: BrushPresets.technicalPen, color: SIMD4(1, 0, 0, 1), isEraser: false, grainOffset: .zero))
        canvas.drawStrokeStamps(stroke.stamps, redraw: true)
        let patch = try XCTUnwrap(canvas.commitStroke(bounds: stroke.bounds, opacity: 1, alphaLocked: false))
        let stack = LayerStack(layers: [layer], activeLayerID: layer.id, showReference: false)
        canvas.composite(stack: stack, strokeOpacity: 1)
        XCTAssertGreaterThan(canvas.sampleColor(at: CGPoint(x: 250, y: 256))?.rgb.r ?? 0, 0.9)
        canvas.apply(patch, useBefore: true)
        canvas.composite(stack: stack, strokeOpacity: 1)
        XCTAssertLessThan(canvas.sampleColor(at: CGPoint(x: 250, y: 256))?.saturation ?? 1, 0.05)
    }
}
