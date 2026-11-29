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
        XCTAssertEqual(LengthUnit.inches.format(inches: 34.5), "34.5 in")
        XCTAssertEqual(LengthUnit.inches.formatHeight(inches: 65), "5 ft 5 in")
        XCTAssertEqual(LengthUnit.inches.formatHeight(inches: 67), "5 ft 7 in")
        XCTAssertEqual(LengthUnit.inches.parseHeight("5 ft 7 in") ?? 0, 67, accuracy: 1e-9)
        XCTAssertEqual(LengthUnit.inches.parseHeight("5'7\"") ?? 0, 67, accuracy: 1e-9)
        XCTAssertEqual(LengthUnit.inches.parseHeight("5′7″") ?? 0, 67, accuracy: 1e-9)
        XCTAssertEqual(LengthUnit.inches.parseHeight("67 1/2") ?? 0, 67.5, accuracy: 1e-9)
        XCTAssertEqual(LengthUnit.centimeters.formatHeight(inches: 65), "165.1 cm")
        XCTAssertNil(LengthUnit.centimeters.parseHeight("5 ft 7 in"))
        XCTAssertEqual(LengthUnit.centimeters.parseHeight("165.1") ?? 0, 65, accuracy: 1e-9)
        XCTAssertNil(LengthUnit.inches.parse("5 ft 7 in"))
        XCTAssertEqual(LengthUnit.heightNote(inches: 65), "5 ft 5 in (165 cm)")
        let parts = HeightAdjust.parts(of: 67)
        XCTAssertEqual(parts.feet, 5)
        XCTAssertEqual(parts.inches, 7, accuracy: 1e-9)
        XCTAssertEqual(HeightAdjust.parts(of: 67.5).inches, 7.5, accuracy: 1e-9)
        XCTAssertEqual(HeightAdjust.total(feet: 5, inches: 8), 68, accuracy: 1e-9)
        XCTAssertEqual(HeightAdjust.total(feet: 7, inches: 11), 90, accuracy: 1e-9)
        XCTAssertEqual(HeightAdjust.total(feet: 2, inches: 0), 36, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(HeightAdjust.inchesRange(feet: 7, current: 6).upperBound, 6.01)
    }

    func testHeightChangesFigureWidth() {
        var measurements = BodyMeasurements()
        measurements.height = 60
        measurements.bust = 36
        measurements.waist = 28
        measurements.fullHip = 40
        let croquis = Croquis(name: "Tall")
        croquis.measurements = measurements
        let shorter = croquis.figure(.front).bounds.width
        measurements.height = 72
        croquis.measurements = measurements
        let taller = croquis.figure(.front).bounds.width
        XCTAssertGreaterThan(shorter, taller + 1, "The same circumferences on a taller body draw a narrower figure")
        XCTAssertFalse(croquis.resolved.heightWasAssumed)
        XCTAssertEqual(croquis.resolved.heightInches, 72, accuracy: 1e-9)
    }

    func testHeightCaptionUsesFeet() {
        let croquis = Croquis(name: "Ada")
        var measurements = BodyMeasurements()
        measurements.height = 65
        measurements.bust = 36
        croquis.measurements = measurements
        let inches = ExportService.caption(for: croquis, view: .front, unit: .inches)
        XCTAssertTrue(inches.contains("Height 5 ft 5 in"), inches)
        XCTAssertTrue(inches.contains("Bust 36 in"), inches)
        XCTAssertFalse(inches.contains("65 in"), inches)
        let centimeters = ExportService.caption(for: croquis, view: .front, unit: .centimeters)
        XCTAssertTrue(centimeters.contains("Height 165.1 cm"), centimeters)
        XCTAssertFalse(centimeters.contains("ft"), centimeters)
    }

    func testMeasurementsOverridePhoto() {
        let photo = PhotoEstimate(values: [.waistWidth: 0.5, .shoulderWidth: 0.25], notes: [])
        let r = ProportionResolver.resolve(measurements: sampleMeasurements, photo: photo)
        XCTAssertEqual(r.sources[.waistWidth], .measurement)
        XCTAssertEqual(r.sources[.shoulderWidth], .photo)
        XCTAssertEqual(r.sources[.calfWidth], .average)
        XCTAssertEqual(r.proportions[.crotch], 36.0 / 66.0, accuracy: 1e-9)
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

    func testBrushLibraryCoversTheDrawingSet() {
        let names = Set(BrushPresets.all.map(\.name))
        for name in ["Hard Round", "Soft Airbrush", "Sketch Pencil", "Chisel Marker", "Chalk"] {
            XCTAssertTrue(names.contains(name), name)
        }
        XCTAssertEqual(BrushPresets.hardRound.hardness, 1)
        XCTAssertEqual(BrushPresets.airbrush.hardness, 0)
        XCTAssertLessThan(BrushPresets.marker.roundness, 0.5)
        XCTAssertNotNil(BrushPresets.pencil.grainPNG)
        XCTAssertNotNil(BrushPresets.chalk.shapePNG)
        XCTAssertEqual(MemoryLayout<Stamp>.stride, 28)
    }

    func testMirrorReflectsAStamp() {
        let stamp = Stamp(x: 40, y: 80, size: 10, angle: 0.4, opacity: 1, aspect: 0.3, flip: 0)
        var guide = MirrorGuide(enabled: true, axis: .vertical, verticalX: 100, horizontalY: 50)
        let vertical = guide.reflectedStamps(of: [stamp])
        XCTAssertEqual(vertical.count, 1)
        XCTAssertEqual(vertical[0].x, 160, accuracy: 0.01)
        XCTAssertEqual(vertical[0].y, 80, accuracy: 0.01)
        XCTAssertEqual(vertical[0].angle, -0.4, accuracy: 0.001)
        XCTAssertEqual(vertical[0].flip, 1)

        guide.axis = .horizontal
        let horizontal = guide.reflectedStamps(of: [stamp])
        XCTAssertEqual(horizontal[0].x, 40, accuracy: 0.01)
        XCTAssertEqual(horizontal[0].y, 20, accuracy: 0.01)
        XCTAssertEqual(horizontal[0].flip, 2)

        guide.axis = .both
        let both = guide.reflectedStamps(of: [stamp])
        XCTAssertEqual(both.count, 3)
        XCTAssertEqual(both[2].x, 160, accuracy: 0.01)
        XCTAssertEqual(both[2].y, 20, accuracy: 0.01)
        XCTAssertEqual(both[2].flip, 0)
        XCTAssertEqual(both[2].angle, Float(0.4 + .pi), accuracy: 0.001)

        guide.axis = .vertical
        let onAxis = Stamp(x: 100, y: 10, size: 4, angle: 0, opacity: 1, aspect: 1)
        XCTAssertTrue(guide.reflectedStamps(of: [onAxis]).isEmpty)

        guide.move(.vertical, to: CGPoint(x: -10, y: 0), width: 100, height: 80)
        XCTAssertEqual(guide.verticalX, 0)
        guide.move(.both, to: CGPoint(x: 40, y: 70), width: 100, height: 80)
        XCTAssertEqual(guide.verticalX, 40)
        XCTAssertEqual(guide.horizontalY, 70)
    }

    func testFloodFillStopsAtALine() {
        let width = 8, height = 6
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let i = (y * width + 3) * 4
            pixels[i + 3] = 255
        }
        let rect = FloodFill.fill(&pixels, width: width, height: height, x: 1, y: 2, straight: FloodFill.Pixel(r: 255, g: 0, b: 0, a: 255), alphaLocked: false)
        XCTAssertEqual(rect?.width, 3)
        XCTAssertEqual(FloodFill.pixel(pixels, width, 1, 2).r, 255)
        XCTAssertEqual(FloodFill.pixel(pixels, width, 5, 2).a, 0)
        XCTAssertEqual(FloodFill.pixel(pixels, width, 3, 2).r, 0)
        XCTAssertEqual(FloodFill.pixel(pixels, width, 3, 2).a, 255)
        // Tapping the same red again changes nothing.
        XCTAssertNil(FloodFill.fill(&pixels, width: width, height: height, x: 1, y: 2, straight: FloodFill.Pixel(r: 255, g: 0, b: 0, a: 255), alphaLocked: false))
    }

    func testSmudgePullsColorForward() {
        let width = 24, height = 16
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 6...9 {
            for x in 4...7 {
                let i = (y * width + x) * 4
                pixels[i] = 255
                pixels[i + 3] = 255
            }
        }
        var smudge = SmudgeBuffer(pixels: pixels, width: width, height: height)
        smudge.move(to: [CGPoint(x: 6, y: 8)], radius: 4, strength: 1, alphaLocked: false)
        smudge.move(to: [CGPoint(x: 16, y: 8)], radius: 4, strength: 1, alphaLocked: false)
        let moved = FloodFill.pixel(smudge.pixels, width, 14, 8)
        XCTAssertGreaterThan(Int(moved.r), 100)
        XCTAssertGreaterThan(Int(moved.a), 100)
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

    func testMirroredTipFlipsOnTheGPU() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal device") }
        let tip = try XCTUnwrap(BrushShapes.grayPNG(width: 32, height: 32) { x, _ in x < 16 ? 1 : 0 })
        var brush = Brush(name: "Half", category: "Test", source: "Test")
        brush.shapePNG = tip
        let canvas = try XCTUnwrap(MetalCanvas(width: 512, height: 256, drawablePixelFormat: .bgra8Unorm, device: device))
        let layer = LayerInfo(name: "Ink")
        canvas.ensureLayer(layer.id)
        let original = Stamp(x: 100, y: 128, size: 64, angle: 0, opacity: 1, aspect: 1, flip: 0)
        let guide = MirrorGuide(enabled: true, axis: .vertical, verticalX: 200, horizontalY: 128)
        canvas.beginStroke(.init(layerID: layer.id, brush: brush, color: SIMD4(1, 0, 0, 1), isEraser: false, grainOffset: .zero))
        canvas.drawStrokeStamps(guide.expand([original]), redraw: true)
        _ = canvas.commitStroke(bounds: guide.expand(CGRect(x: 60, y: 90, width: 90, height: 80)), opacity: 1, alphaLocked: false)
        canvas.composite(stack: LayerStack(layers: [layer], activeLayerID: layer.id, showReference: false), strokeOpacity: 1)
        XCTAssertGreaterThan(canvas.sampleColor(at: CGPoint(x: 80, y: 128))?.rgb.r ?? 0, 0.8)
        XCTAssertLessThan(canvas.sampleColor(at: CGPoint(x: 120, y: 128))?.saturation ?? 1, 0.15)
        XCTAssertGreaterThan(canvas.sampleColor(at: CGPoint(x: 320, y: 128))?.rgb.r ?? 0, 0.8)
        XCTAssertLessThan(canvas.sampleColor(at: CGPoint(x: 280, y: 128))?.saturation ?? 1, 0.15)
    }

    func testStudioMirrorFillAndSmudge() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal device") }
        let controller = StudioController(documentData: nil)
        controller.attach(drawablePixelFormat: .bgra8Unorm, device: device)
        controller.brush = BrushPresets.hardRound
        controller.brush.size = 28
        controller.brush.opacity = 1
        controller.brush.streamline = 0
        controller.brush.spacing = 0.02
        controller.color = HSBColor(hue: 0, saturation: 1, brightness: 1)
        controller.mirror.enabled = true
        controller.mirror.axis = .vertical
        let axis = controller.mirror.verticalX
        func sample(_ point: CGPoint, time: TimeInterval = 0) -> StrokeSample {
            StrokeSample(point: point, pressure: 1, altitude: .pi / 2, azimuth: 0, time: time)
        }
        let x = axis - 180
        let y = 500.0
        controller.beginStroke(sample(CGPoint(x: x, y: y), time: 0))
        for i in 1...8 {
            controller.continueStroke([sample(CGPoint(x: x, y: y + Double(i) * 6), time: Double(i) * 0.016)], predicted: [])
        }
        controller.endStroke()
        controller.renderComposite()
        XCTAssertGreaterThan(controller.canvas?.sampleColor(at: CGPoint(x: x, y: y + 20))?.rgb.r ?? 0, 0.8)
        XCTAssertGreaterThan(controller.canvas?.sampleColor(at: CGPoint(x: axis + 180, y: y + 20))?.rgb.r ?? 0, 0.8)
        controller.undoLast()
        controller.renderComposite()
        XCTAssertLessThan(controller.canvas?.sampleColor(at: CGPoint(x: x, y: y + 20))?.saturation ?? 1, 0.08)

        func line(_ from: CGPoint, _ to: CGPoint) {
            controller.beginStroke(sample(from))
            for i in 1...16 {
                let t = Double(i) / 16
                controller.continueStroke([sample(CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t), time: t)], predicted: [])
            }
            controller.endStroke()
        }
        let box = CGRect(x: axis - 220, y: 900, width: 90, height: 90)
        line(CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY))
        line(CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY))
        line(CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY))
        line(CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.minX, y: box.minY))
        controller.tool = .fill
        controller.beginStroke(sample(CGPoint(x: box.midX, y: box.midY)))
        controller.renderComposite()
        XCTAssertGreaterThan(controller.canvas?.sampleColor(at: CGPoint(x: box.midX, y: box.midY))?.rgb.r ?? 0, 0.8)
        let mirroredX = axis + (axis - box.midX)
        XCTAssertGreaterThan(controller.canvas?.sampleColor(at: CGPoint(x: mirroredX, y: box.midY))?.rgb.r ?? 0, 0.8)
        XCTAssertLessThan(controller.canvas?.sampleColor(at: CGPoint(x: 30, y: 30))?.saturation ?? 1, 0.08)

        controller.tool = .smudge
        controller.mirror.enabled = false
        controller.brush.size = 40
        controller.brush.opacity = 1
        let outside = CGPoint(x: box.maxX + 40, y: box.midY)
        XCTAssertLessThan(controller.canvas?.sampleColor(at: outside)?.saturation ?? 1, 0.08)
        controller.beginStroke(sample(CGPoint(x: box.maxX, y: box.midY)))
        controller.continueStroke([sample(CGPoint(x: outside.x, y: outside.y), time: 0.08)], predicted: [])
        controller.endStroke()
        controller.renderComposite()
        XCTAssertGreaterThan(controller.canvas?.sampleColor(at: outside)?.rgb.r ?? 0, 0.25)
    }
}
