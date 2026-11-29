// Runs on a Mac without Xcode (Command Line Tools are enough): checks the engine and croquis logic,
// and compiles Shaders.metal at runtime to draw a real stroke on the GPU.
// Usage: Scripts/check-logic.sh
import CoreGraphics
import Foundation
import Metal

var failures = 0
var passes = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    if condition() { passes += 1 } else { failures += 1; print("FAIL (line \(line)): \(message)") }
}

// Units
check(abs(LengthUnit.centimeters.fromInches(10) - 25.4) < 1e-9, "10 in = 25.4 cm")
check(abs((LengthUnit.inches.parse("34 1/2") ?? 0) - 34.5) < 1e-9, "parse 34 1/2")
check(abs((LengthUnit.centimeters.parse("88,9") ?? 0) - 35) < 1e-9, "parse 88,9 cm")
check(LengthUnit.inches.format(inches: 34.5) == "34.5 in", "format")

// Resolver: a typed tape wins. An empty field stays on the average. A photo is ignored.
var m = BodyMeasurements()
m.height = 66; m.bust = 36; m.waist = 28; m.fullHip = 40; m.inseam = 30
let photo = PhotoEstimate(values: [.waistWidth: 0.5, .shoulderWidth: 0.25, .knee: 0.73], notes: [])
let r = ProportionResolver.resolve(measurements: m, photo: photo)
check(r.sources[.waistWidth] == .measurement, "measurement wins over photo")
check(r.sources[.shoulderWidth] == .average, "an empty field stays average, not the photo")
check(abs(r.proportions[.shoulderWidth] - BodyProportions.average[.shoulderWidth]) < 1e-9, "photo shoulder is not applied")
check(r.sources[.calfWidth] == .average, "average fills the rest")
check(abs(r.proportions[.crotch] - (36.0 / 66.0)) < 1e-9, "inseam sets crotch")
check(abs(r.proportions[.waistWidth] * 66 * 2.75 - 28) < 1e-6, "waist width round-trips")
check(abs(r.proportions[.waistWidth] - 0.5) > 0.2, "photo does not replace the typed waist")

func resolvedBody(_ fill: (inout BodyMeasurements) -> Void) -> ResolvedProportions {
    var body = BodyMeasurements()
    body.height = 66
    fill(&body)
    return ProportionResolver.resolve(measurements: body, photo: nil)
}
let narrow = resolvedBody { $0.bust = 34; $0.fullHip = 36 }
let full = resolvedBody { $0.bust = 44; $0.fullHip = 48 }
let bustRatio = full.proportions[.bustWidth] / narrow.proportions[.bustWidth]
let hipRatio = full.proportions[.hipWidth] / narrow.proportions[.hipWidth]
check(abs(bustRatio - 44.0 / 34.0) < 0.02, "bust widths follow 44/34, got \(bustRatio)")
check(abs(hipRatio - 48.0 / 36.0) < 0.02, "hip widths follow 48/36, got \(hipRatio)")
func torsoWidth(_ proportions: BodyProportions, _ key: ProportionKey) -> CGFloat {
    let figure = CroquisGeometry.make(proportions: proportions, mode: .trueToBody, pose: .standing, view: .front)
    return CroquisGeometry.width(of: figure.body, atY: figure.levels[key] ?? 0)
}
let drawnBust = torsoWidth(full.proportions, .bustLine) / torsoWidth(narrow.proportions, .bustLine)
let drawnHip = torsoWidth(full.proportions, .hipLine) / torsoWidth(narrow.proportions, .hipLine)
check(abs(drawnBust - 44.0 / 34.0) < 0.04, "drawn bust follows 44/34, got \(drawnBust)")
check(abs(drawnHip - 48.0 / 36.0) < 0.04, "drawn hip follows 48/36, got \(drawnHip)")
let fashionBust = CroquisGeometry.figureProportions(full.proportions, mode: .fashion)[.bustWidth]
    / CroquisGeometry.figureProportions(narrow.proportions, mode: .fashion)[.bustWidth]
check(abs(fashionBust - 44.0 / 34.0) < 0.02, "fashion keeps the bust ratio, got \(fashionBust)")

let longLeg = resolvedBody { $0.inseam = 40 }
check(abs(longLeg.proportions[.crotch] - (66.0 - 40.0) / 66.0) < 0.012, "long inseam is not pulled back to the average crotch")
let nape = resolvedBody { $0.napeToWaist = 12 }
let expectedWaist = BodyProportions.average[.neckBase] + 12.0 / 66.0
check(abs(nape.proportions[.waistLine] - expectedWaist) < 0.012, "nape to waist sets the waist line")
check(abs(nape.proportions[.highHipLine] - (nape.proportions[.waistLine] + 4.0 / 66.0)) < 0.012, "high hip sits 4 in below the waist")
let highHip = resolvedBody { $0.highHip = 38 }
check(abs(highHip.proportions[.highHipWidth] * 66 * 2.72 - 38) < 1e-4, "high hip circumference")
let typedThigh = resolvedBody { $0.fullHip = 48; $0.thigh = 20 }
check(abs(typedThigh.proportions[.thighWidth] * 66 * 3.1 - 20) < 1e-3, "typed thigh is not replaced by the hip")
let taller = ProportionResolver.resolve(measurements: { var b = BodyMeasurements(); b.height = 72; b.bust = 36; return b }(), photo: nil)
let shorter = ProportionResolver.resolve(measurements: { var b = BodyMeasurements(); b.height = 60; b.bust = 36; return b }(), photo: nil)
check(shorter.proportions[.bustWidth] > taller.proportions[.bustWidth] * 1.15, "height scales the bust width")
let neck = resolvedBody { $0.neck = 16 }
check(abs(neck.proportions[.neckWidth] * 66 * 3.1 - 16) < 1e-3, "neck circumference")
let arm = resolvedBody { $0.upperArm = 14 }
check(abs(arm.proportions[.upperArmWidth] * 66 * 3.1 - 14) < 1e-3, "upper arm circumference")
let calf = resolvedBody { $0.calf = 16 }
check(abs(calf.proportions[.calfWidth] * 66 * 3.1 - 16) < 1e-3, "calf circumference")
let shoulder = resolvedBody { $0.shoulderWidth = 16 }
check(abs(shoulder.proportions[.shoulderWidth] * 66 - 16 * 1.04) < 1e-3, "shoulder width")
let under = resolvedBody { $0.underbust = 32 }
check(abs(under.proportions[.underbustWidth] * 66 * 2.80 - 32) < 1e-3, "underbust circumference")

let sexBody = resolvedBody { $0.bust = 38; $0.fullHip = 42 }.proportions
func roles(_ figure: CroquisFigure, _ role: String) -> Int { figure.formLines.filter { $0.role == role }.count }
let femaleFront = CroquisGeometry.make(proportions: sexBody, mode: .trueToBody, pose: .standing, view: .front, sex: .female)
let maleFront = CroquisGeometry.make(proportions: sexBody, mode: .trueToBody, pose: .standing, view: .front, sex: .male)
let femaleBack = CroquisGeometry.make(proportions: sexBody, mode: .trueToBody, pose: .standing, view: .back, sex: .female)
let maleBack = CroquisGeometry.make(proportions: sexBody, mode: .trueToBody, pose: .standing, view: .back, sex: .male)
check(roles(femaleFront, "underbust") == 2, "female front has two under-bust curves")
check(roles(maleFront, "underbust") == 0, "male front has no under-bust cups")
check(roles(femaleFront, "crotch") == 1 && roles(maleFront, "crotch") == 1, "front barbie seam")
check(roles(femaleBack, "glute") == 2 && roles(maleBack, "glute") == 2, "both backs have a glute curve on each side")
check(roles(femaleBack, "crotch") == 1 && roles(maleBack, "crotch") == 1, "back barbie seam")
check(roles(femaleBack, "underbust") == 0 && roles(maleBack, "underbust") == 0, "backs have no breast curves")
let bustAt: (CroquisFigure) -> CGFloat = { CroquisGeometry.width(of: $0.body, atY: $0.levels[.bustLine] ?? 0) }
check(abs(bustAt(femaleFront) - bustAt(maleFront)) < 0.5, "sex does not change the bust width")
var levelsOK = true
var prev = 0.0
for key in ProportionKey.levels { if r.proportions[key] <= prev { levelsOK = false }; prev = r.proportions[key] }
check(levelsOK, "levels in order")

// Geometry
for mode in FigureMode.allCases {
    for pose in FigurePose.allCases {
        let front = CroquisGeometry.make(proportions: r.proportions, mode: mode, pose: pose, view: .front)
        let back = CroquisGeometry.make(proportions: r.proportions, mode: mode, pose: pose, view: .back)
        check(!front.body.isEmpty && front.arms.count == 2, "figure built \(mode) \(pose)")
        check(abs(front.bounds.width - back.bounds.width) < 0.5 && abs(front.bounds.height - back.bounds.height) < 0.5, "front/back same size \(mode) \(pose)")
        check(abs(front.bounds.midX + back.bounds.midX) < 0.5, "back mirrors front \(mode) \(pose)")
        check(front.bounds.maxY <= 1001 && front.bounds.minY >= -1, "figure fits height \(mode) \(pose): \(front.bounds)")
        check(back.keypoints[.nose] == nil && front.keypoints[.nose] != nil, "back hides face keypoints")
    }
}
let fashion = CroquisGeometry.figureProportions(r.proportions, mode: .fashion)
check(abs(fashion.headsTall - 9) < 0.01, "fashion mode is 9 heads")
let walk = CroquisGeometry.make(proportions: r.proportions, mode: .fashion, pose: .walking, view: .front)
if let ankle = walk.keypoints[.rightAnkle], let neck = walk.keypoints[.neck] {
    check(abs(ankle.x - neck.x) < 15, "walking: weight ankle under the neck")
}
let posePNG = BitmapExport.poseMapPNG(walk, size: CGSize(width: 832, height: 1216))
check((posePNG?.count ?? 0) > 1000, "pose map PNG")
let silhouette = BitmapExport.silhouettePNG(walk, size: CGSize(width: 416, height: 608))
check((silhouette?.count ?? 0) > 500, "silhouette PNG")
let styled = BitmapExport.png(size: CGSize(width: 384, height: 512)) { ctx, rect in
    CroquisRenderer.draw(walk, style: CroquisStyle(), in: ctx, rect: rect)
}
check((styled?.count ?? 0) > 1000, "styled figure PNG")
if let dir = ProcessInfo.processInfo.environment["CROQUIS_PREVIEW_DIR"] {
    for view in FigureView.allCases {
        for pose in FigurePose.allCases {
            let f = CroquisGeometry.make(proportions: r.proportions, mode: .fashion, pose: pose, view: view)
            let data = BitmapExport.png(size: CGSize(width: 600, height: 800)) { ctx, rect in
                ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(rect)
                CroquisRenderer.draw(f, style: CroquisStyle(), in: ctx, rect: rect)
            }
            try? data?.write(to: URL(fileURLWithPath: "\(dir)/figure-\(view.rawValue)-\(pose.rawValue).png"))
        }
    }
    try? posePNG?.write(to: URL(fileURLWithPath: "\(dir)/posemap-walking.png"))
}

// Photo estimate from synthetic landmarks
let landmarks = PhotoLandmarks(imageWidth: 1000, imageHeight: 2000, joints: [
    "nose": .init(x: 0.5, y: 0.1), "neck": .init(x: 0.5, y: 0.18), "leftShoulder": .init(x: 0.58, y: 0.19), "rightShoulder": .init(x: 0.42, y: 0.19),
    "leftHip": .init(x: 0.55, y: 0.5), "rightHip": .init(x: 0.45, y: 0.5), "leftKnee": .init(x: 0.54, y: 0.72), "rightKnee": .init(x: 0.46, y: 0.72),
    "leftAnkle": .init(x: 0.54, y: 0.94), "rightAnkle": .init(x: 0.46, y: 0.94), "root": .init(x: 0.5, y: 0.5)
], maskRows: (0..<200).compactMap { i in
    let y = Double(i) / 200
    guard y > 0.03, y < 0.54 else { return nil }
    let half = y < 0.3 ? 0.09 : (y < 0.4 ? 0.09 - (y - 0.3) * 0.25 : 0.065 + (y - 0.4) * 0.3)
    return MaskRow(y: y, left: 0.5 - half, right: 0.5 + half)
}, maskTop: 0.03, maskBottom: 0.97)
let estimate = PhotoEstimate(landmarks: landmarks)
check(estimate != nil, "photo estimate")
if let estimate {
    check((estimate.values[.waistLine] ?? 0) > (estimate.values[.shoulderLine] ?? 1), "waist below shoulders")
    check(estimate.values[.crotch] != nil, "crotch found from mask gap")
}

// ZIP round trip and CRC
check(CRC32.checksum(Data("123456789".utf8)) == 0xCBF4_3926, "CRC32 check value")
let zipped = ZipArchive.write([("a.txt", Data("hello".utf8)), ("dir/b.bin", Data([1, 2, 3]))])
if let zip = try? ZipArchive(data: zipped) {
    check(zip.entries.count == 2, "zip entries")
    check((try? zip.contents(of: "dir/b.bin")) == Data([1, 2, 3]), "zip stored entry")
} else { check(false, "zip reads back") }

// Deflate: use the system zip tool when present
let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("croquis-check-\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

// Procreate brush: build a real keyed archive with class name SilicaBrush, zip it with `zip -D` (deflate).
final class FakeSilica: NSObject, NSCoding {
    func encode(with coder: NSCoder) {
        coder.encode("Test Inker" as NSString, forKey: "name")
        coder.encode(0.4, forKey: "paintSize")
        coder.encode(0.15, forKey: "plotSpacing")
        coder.encode(0.7, forKey: "dynamicsPressureSize")
        coder.encode(true, forKey: "shapeAzimuth")
        coder.encode(0.5, forKey: "plotSmoothing")
    }
    init?(coder: NSCoder) { nil }
    override init() {}
}
let archiver = NSKeyedArchiver(requiringSecureCoding: false)
archiver.setClassName("SilicaBrush", for: FakeSilica.self)
archiver.encode(FakeSilica(), forKey: NSKeyedArchiveRootObjectKey)
archiver.finishEncoding()
let archiveData = archiver.encodedData
let settings = SilicaSettings(archive: archiveData)
check(settings.string("name") == "Test Inker", "SilicaBrush name via UID (got \(settings.string("name") ?? "nil"), keys \(settings.keys))")
check(abs((settings.number("paintSize") ?? 0) - 0.4) < 1e-6, "SilicaBrush paintSize")
check(settings.bool("shapeAzimuth") == true, "SilicaBrush bool")
let brushDir = tmp.appendingPathComponent("brush")
try? FileManager.default.createDirectory(at: brushDir, withIntermediateDirectories: true)
try? archiveData.write(to: brushDir.appendingPathComponent("Brush.archive"))
try? BrushShapes.roundTipPNG(hardness: 0.5)?.write(to: brushDir.appendingPathComponent("Shape.png"))
try? BrushShapes.paperGrainPNG(seed: 1)?.write(to: brushDir.appendingPathComponent("Grain.png"))
let zipTool = Process()
zipTool.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
zipTool.currentDirectoryURL = brushDir
zipTool.arguments = ["-q", "-r", "-D", "../Test.brush", "."]
try? zipTool.run(); zipTool.waitUntilExit()
if let brushData = try? Data(contentsOf: tmp.appendingPathComponent("Test.brush")) {
    do {
        let result = try BrushImporter.importFile(data: brushData, filename: "Test.brush")
        let b = result.brushes[0]
        check(b.name == "Test Inker", "imported brush name")
        check(b.rotationMode == .azimuth, "imported azimuth")
        check(abs(b.size - 100) < 0.01, "imported size")
        check(b.shapePNG != nil && b.grainPNG != nil, "imported shape and grain (deflated)")
        check(abs(b.streamline - 0.5) < 1e-6, "imported streamline")
    } catch { check(false, "brush import threw \(error)") }
} else { print("note: /usr/bin/zip unavailable, skipped deflate brush check") }

// Brush JSON round trip
if let json = try? BrushPresets.pencil.exportJSON(), let back = try? Brush.importJSON(json).first {
    check(back.name == "Sketch Pencil" && back.shapePNG == BrushPresets.pencil.shapePNG && back.id != BrushPresets.pencil.id, "brush JSON round trip")
} else { check(false, "brush JSON") }

// Stroke engine
var engine = StrokeEngine(brush: BrushPresets.fineliner, seed: 42)
for i in 0..<60 {
    engine.add(StrokeSample(point: CGPoint(x: 100 + Double(i) * 5, y: 200), pressure: 0.5 + Double(i) / 120, altitude: .pi / 2, azimuth: 0, time: Double(i) * 0.008))
}
engine.finish()
check(engine.stamps.count > 50, "stamps along a 300px line (\(engine.stamps.count))")
check(engine.stamps.first!.size < engine.stamps[engine.stamps.count / 2].size, "start taper")
check(engine.stamps.last!.size < engine.stamps[engine.stamps.count / 2].size, "end taper")
var engine2 = StrokeEngine(brush: BrushPresets.fineliner, seed: 42)
for i in 0..<60 {
    engine2.add(StrokeSample(point: CGPoint(x: 100 + Double(i) * 5, y: 200), pressure: 0.5 + Double(i) / 120, altitude: .pi / 2, azimuth: 0, time: Double(i) * 0.008))
}
engine2.finish()
check(engine.stamps == engine2.stamps, "strokes are deterministic for a seed")

// Colors and swatches
let c = HSBColor(hex: "#FF2BD6")!
check(c.hex == "#FF2BD6", "HSB hex round trip")
let swatchJSON = #"[{"name":"Neons","swatches":[{"hue":0.9,"saturation":0.8,"brightness":1,"alpha":1},null]}]"#
let swatchZip = ZipArchive.write([("Swatches.json", Data(swatchJSON.utf8))])
let palettes = try? SwatchesImporter.palettes(from: swatchZip, fallbackName: "x")
check(palettes?.first?.colors.count == 1 && palettes?.first?.name == "Neons", "swatches import")

// Document round trip
var doc = StudioDocument.empty()
let firstLayer = doc.manifest.front.layers[0].id
doc.layerPNGs[StudioDocument.key(.front, firstLayer)] = BrushShapes.roundTipPNG(hardness: 0.5)
if let encoded = try? doc.encoded(), let decoded = try? StudioDocument.decode(encoded) {
    check(decoded.manifest.front.layers.count == 3 && decoded.layerPNGs.count == 1, "document round trip")
} else { check(false, "document encode/decode") }

// ComfyUI placeholder fill
let template = Data(#"{"8":{"inputs":{"seed":"{{SEED}}","text":"a {{POSITIVE}} b"}}}"#.utf8)
if let filled = try? ComfyUIGenerator.fill(template: template, values: ["SEED": 7, "POSITIVE": "croquis"]),
   let inputs = (filled["8"] as? [String: Any])?["inputs"] as? [String: Any] {
    check(inputs["seed"] as? Int == 7 && inputs["text"] as? String == "a croquis b", "ComfyUI fill")
} else { check(false, "ComfyUI fill") }
let bundled = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "CroquisMe/Resources/comfyui_croquis_workflow_api.json")
if let data = try? Data(contentsOf: bundled), let filled = try? ComfyUIGenerator.fill(template: data, values: ["SEED": 1, "WIDTH": 832, "HEIGHT": 1216, "STEPS": 30, "CFG": 6.5, "POSITIVE": "p", "NEGATIVE": "n", "POSE_IMAGE": "x.png"]) {
    let latent = (filled["7"] as? [String: Any])?["inputs"] as? [String: Any]
    check(latent?["width"] as? Int == 832, "bundled workflow fills numbers")
}
check(GeneratorSettings.isLocalHost("http://192.168.1.20:8188") && !GeneratorSettings.isLocalHost("https://example.com"), "local host detection")
check(PromptBuilder.positive(view: .back, pose: .walking, mode: .fashion, proportions: r.proportions, style: .cleanLineArt, coverage: .bodysuit, subject: "woman", extra: "").contains("adult woman"), "prompt says adult")

// GPU: compile the shaders from source and draw a stroke.
let shaderPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "CroquisMe/Engine/Shaders.metal"
if let device = MTLCreateSystemDefaultDevice(), let source = try? String(contentsOfFile: shaderPath, encoding: .utf8) {
    do {
        let library = try device.makeLibrary(source: source, options: nil)
        guard let canvas = MetalCanvas(width: 512, height: 512, drawablePixelFormat: .bgra8Unorm, device: device, library: library) else {
            check(false, "MetalCanvas init"); exit(1)
        }
        let layer = LayerInfo(name: "Ink")
        canvas.ensureLayer(layer.id)
        var stroke = StrokeEngine(brush: BrushPresets.technicalPen, sizeScale: 4, seed: 3)
        for i in 0..<40 { stroke.add(StrokeSample(point: CGPoint(x: 50 + Double(i) * 10, y: 256), pressure: 1, altitude: .pi / 2, azimuth: 0, time: Double(i) * 0.01)) }
        stroke.finish()
        canvas.beginStroke(.init(layerID: layer.id, brush: BrushPresets.technicalPen, color: SIMD4(1, 0, 0, 1), isEraser: false, grainOffset: .zero))
        canvas.drawStrokeStamps(stroke.stamps, redraw: true)
        let patch = canvas.commitStroke(bounds: stroke.bounds, opacity: 1, alphaLocked: false)
        check(patch != nil, "stroke committed with undo patch")
        let stack = LayerStack(layers: [layer], activeLayerID: layer.id, showReference: false)
        canvas.composite(stack: stack, strokeOpacity: 1)
        let onLine = canvas.sampleColor(at: CGPoint(x: 250, y: 256))
        let offLine = canvas.sampleColor(at: CGPoint(x: 250, y: 100))
        check(onLine.map { $0.rgb.r > 0.9 && $0.rgb.g < 0.1 } ?? false, "red pixel on the stroke")
        check(offLine.map { $0.brightness > 0.95 && $0.saturation < 0.05 } ?? false, "white paper off the stroke")
        var multiply = layer; multiply.blendMode = .multiply
        canvas.composite(stack: LayerStack(layers: [multiply], activeLayerID: layer.id, showReference: false), strokeOpacity: 1)
        check(canvas.sampleColor(at: CGPoint(x: 250, y: 256)).map { $0.rgb.r > 0.9 } ?? false, "multiply over white keeps red")
        if let patch { canvas.apply(patch, useBefore: true) }
        canvas.composite(stack: stack, strokeOpacity: 1)
        check(canvas.sampleColor(at: CGPoint(x: 250, y: 256)).map { $0.saturation < 0.05 } ?? false, "undo removes the stroke")
        if let dir = ProcessInfo.processInfo.environment["CROQUIS_PREVIEW_DIR"] {
            let layer2 = LayerInfo(name: "Pencil")
            canvas.ensureLayer(layer2.id)
            var y = 60.0
            for preset in BrushPresets.all where !preset.isEraserDefault {
                var e = StrokeEngine(brush: preset, sizeScale: 0.8, seed: 9)
                for i in 0..<50 {
                    let t = Double(i) / 49
                    e.add(StrokeSample(point: CGPoint(x: 40 + t * 430, y: y + sin(t * 6) * 12), pressure: sin(t * .pi), altitude: 1.2, azimuth: 0.5, time: t * 0.6))
                }
                e.finish()
                canvas.beginStroke(.init(layerID: layer2.id, brush: preset, color: SIMD4(0.1, 0.1, 0.12, 1), isEraser: false, grainOffset: .zero))
                canvas.drawStrokeStamps(e.stamps, redraw: true)
                _ = canvas.commitStroke(bounds: e.bounds, opacity: Float(preset.opacity), alphaLocked: false)
                y += 52
            }
            if let image = canvas.flattened(stack: LayerStack(layers: [layer2], activeLayerID: layer2.id, showReference: false)), let png = BitmapExport.pngData(image) {
                try? png.write(to: URL(fileURLWithPath: "\(dir)/brush-presets.png"))
            }
        }
    } catch {
        check(false, "Shaders.metal failed to compile: \(error)")
    }
} else {
    print("note: no Metal device; GPU checks skipped")
}

print("\(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
