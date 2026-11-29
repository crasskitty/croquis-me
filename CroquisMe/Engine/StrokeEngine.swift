import CoreGraphics
import Foundation

/// One input sample from Apple Pencil or a finger, in canvas pixels.
struct StrokeSample {
    var point: CGPoint
    /// 0...1. Fingers report 1 (or a fixed value) because they have no pressure.
    var pressure: Double
    /// Radians; pi/2 is the Pencil standing straight up.
    var altitude: Double
    /// Radians in canvas space.
    var azimuth: Double
    var time: TimeInterval
}

/// What the GPU draws: one textured quad per stamp. Layout matches `StampInstance` in Shaders.metal.
struct Stamp: Equatable {
    var x: Float
    var y: Float
    var size: Float
    var angle: Float
    var opacity: Float
    var aspect: Float
    /// 0 = as drawn, 1 = flip the tip left-right, 2 = flip it top-bottom. Mirrors use this so a chisel matches.
    /// Layout is the `StampInstance` struct in Shaders.metal; keep the fields in this order.
    var flip: Float = 0
}

/// Turns samples into evenly spaced stamps along a smoothed path, applying the brush's dynamics.
/// Pure Swift with no GPU, so it is unit-tested.
struct StrokeEngine {
    let brush: Brush
    /// Multiplies the brush size (the quick size slider).
    var sizeScale: Double = 1
    var opacityScale: Double = 1

    private(set) var stamps: [Stamp] = []
    private var smoothed: [StrokeSample] = []
    private var distanceSinceStamp: Double = 0
    private var totalLength: Double = 0
    private var lastDirection: Double = 0
    private var random: BrushShapes.SeededRandom
    private var lastEmitted: CGPoint?
    /// How many stamps the caller has already drawn.
    var drawnCount = 0
    /// Arc length at each stamp, for the end taper.
    private(set) var stampDistances: [Double] = []

    init(brush: Brush, sizeScale: Double = 1, opacityScale: Double = 1, seed: UInt64 = UInt64(Date().timeIntervalSince1970 * 1000)) {
        self.brush = brush
        self.sizeScale = sizeScale
        self.opacityScale = opacityScale
        self.random = BrushShapes.SeededRandom(seed: seed)
    }

    var baseSize: Double { min(brush.size * sizeScale, brush.maxSize * 2) }

    /// Adds a sample and returns how many new stamps it produced.
    @discardableResult
    mutating func add(_ raw: StrokeSample) -> Int {
        let before = stamps.count
        var sample = raw
        if let last = smoothed.last {
            // Streamline: the drawn point trails the pen, more strongly at higher settings.
            let follow = 1 - min(brush.streamline, 0.98) * 0.92
            sample.point = CGPoint(x: last.point.x + (raw.point.x - last.point.x) * follow,
                                   y: last.point.y + (raw.point.y - last.point.y) * follow)
        }
        smoothed.append(sample)
        if smoothed.count == 1 {
            emit(at: sample.point, sample: sample, velocity: 0)
            return stamps.count - before
        }
        // Quadratic curve between midpoints, through the previous sample as the control point.
        let n = smoothed.count
        let a = smoothed[n - 2], b = smoothed[n - 1]
        let p0 = n >= 3 ? mid(smoothed[n - 3].point, a.point) : a.point
        let p1 = a.point
        let p2 = mid(a.point, b.point)
        walkCurve(p0, p1, p2, from: n >= 3 ? smoothed[n - 3] : a, to: b)
        return stamps.count - before
    }

    /// Finishes the stroke: draws the last half segment and applies the end taper.
    mutating func finish() {
        let n = smoothed.count
        if n >= 2 {
            let a = smoothed[n - 2], b = smoothed[n - 1]
            walkCurve(mid(a.point, b.point), b.point, b.point, from: a, to: b)
        }
        applyEndTaper()
    }

    /// Stamps a tentative continuation for predicted touches, without changing this stroke.
    func predictedStamps(_ predicted: [StrokeSample]) -> [Stamp] {
        var copy = self
        copy.stamps = []
        for sample in predicted { copy.add(sample) }
        return copy.stamps
    }

    private mutating func walkCurve(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, from s0: StrokeSample, to s1: StrokeSample) {
        let approxLength = Double(distance(p0, p1) + distance(p1, p2))
        guard approxLength > 0.001 else { return }
        let steps = max(2, Int(approxLength / 0.75))
        let dt = max(s1.time - s0.time, 0.001)
        let velocity = Double(distance(s0.point, s1.point)) / (dt * 1000) // px per ms
        func sample(at t: Double, point: CGPoint) -> StrokeSample {
            StrokeSample(
                point: point,
                pressure: s0.pressure + (s1.pressure - s0.pressure) * t,
                altitude: s0.altitude + (s1.altitude - s0.altitude) * t,
                azimuth: s1.azimuth,
                time: s0.time + (s1.time - s0.time) * t)
        }
        var previous = p0
        var previousT = 0.0
        for i in 1...steps {
            let t = Double(i) / Double(steps)
            let point = quad(p0, p1, p2, CGFloat(t))
            let segment = Double(distance(previous, point))
            totalLength += segment
            if segment > 0.0001 { lastDirection = atan2(Double(point.y - previous.y), Double(point.x - previous.x)) }
            // Place stamps at exact arc-length intervals, several per step if the spacing is tiny,
            // so density never jumps when the brush size crosses the step length.
            var used = 0.0
            while segment > 0.0001 {
                let spacing = max(0.25, brush.spacing * currentSize(sample(at: t, point: point), velocity: velocity))
                let needed = spacing - distanceSinceStamp
                if used + needed > segment { break }
                used += needed
                distanceSinceStamp = 0
                let f = used / segment
                let stampPoint = CGPoint(x: previous.x + (point.x - previous.x) * f, y: previous.y + (point.y - previous.y) * f)
                emit(at: stampPoint, sample: sample(at: previousT + (t - previousT) * f, point: stampPoint), velocity: velocity)
            }
            distanceSinceStamp += segment - used
            previous = point
            previousT = t
        }
    }

    private func curve(_ pressure: Double) -> Double { pow(min(max(pressure, 0), 1), brush.pressureGamma) }

    /// Applies a dynamics amount: 0 = no effect, 1 = full effect, negative = inverted.
    private func dynamic(_ amount: Double, _ input: Double) -> Double {
        if amount >= 0 { return 1 - amount + amount * input }
        return 1 + amount * input
    }

    private func tilt(_ sample: StrokeSample) -> Double { 1 - min(max(sample.altitude / (.pi / 2), 0), 1) }

    private func currentSize(_ sample: StrokeSample, velocity: Double) -> Double {
        var size = baseSize
        size *= dynamic(brush.pressureSize, curve(sample.pressure))
        size *= 1 + brush.tiltSize * tilt(sample) * 1.5
        size *= dynamic(-brush.velocitySize, min(velocity / 3, 1))
        if brush.taperStart > 0, totalLength < brush.taperStart {
            let t = totalLength / brush.taperStart
            size *= brush.taperMinFraction + (1 - brush.taperMinFraction) * t * t * (3 - 2 * t)
        }
        return max(size, baseSize * brush.minSizeFraction, 0.5)
    }

    private mutating func emit(at point: CGPoint, sample: StrokeSample, velocity: Double) {
        var size = currentSize(sample, velocity: velocity)
        if brush.jitterSize > 0 { size *= 1 - brush.jitterSize * random.next() * 0.9 }

        var opacity = brush.flow * opacityScale
        opacity *= dynamic(brush.pressureOpacity, curve(sample.pressure))
        opacity *= dynamic(brush.tiltOpacity, tilt(sample))
        opacity *= dynamic(-brush.velocityOpacity, min(velocity / 3, 1))
        if brush.jitterOpacity > 0 { opacity *= 1 - brush.jitterOpacity * random.next() }

        var angle = brush.angle * .pi / 180
        switch brush.rotationMode {
        case .fixed: break
        case .followStroke: angle += lastDirection
        case .azimuth: angle += sample.azimuth
        case .random: angle += random.next() * 2 * .pi
        }
        if brush.jitterAngle > 0 { angle += (random.next() - 0.5) * 2 * .pi * brush.jitterAngle }

        var position = point
        if brush.scatter > 0 {
            let offset = (random.next() - 0.5) * 2 * brush.scatter * size
            let normal = lastDirection + .pi / 2
            position.x += CGFloat(cos(normal) * offset)
            position.y += CGFloat(sin(normal) * offset)
        }
        stamps.append(Stamp(x: Float(position.x), y: Float(position.y), size: Float(size), angle: Float(angle),
                            opacity: Float(min(max(opacity, 0), 1)), aspect: Float(brush.roundness)))
        stampDistances.append(totalLength)
        lastEmitted = position
    }

    /// Shrinks the last `taperEnd` pixels. Callers redraw the whole stroke afterwards when this changes stamps.
    private mutating func applyEndTaper() {
        guard brush.taperEnd > 0, !stamps.isEmpty else { return }
        for index in stamps.indices {
            let remaining = totalLength - stampDistances[index]
            guard remaining < brush.taperEnd else { continue }
            let t = remaining / brush.taperEnd
            let factor = brush.taperMinFraction + (1 - brush.taperMinFraction) * t * t * (3 - 2 * t)
            stamps[index].size = max(Float(Double(stamps[index].size) * factor), 0.5)
        }
        drawnCount = 0 // ask for a full redraw
    }

    var needsFullRedraw: Bool { drawnCount == 0 && !stamps.isEmpty }

    /// Bounding box of every stamp, for undo.
    var bounds: CGRect {
        guard let first = stamps.first else { return .null }
        var rect = CGRect(x: CGFloat(first.x), y: CGFloat(first.y), width: 0, height: 0)
        for stamp in stamps {
            let r = CGFloat(stamp.size) * 0.75 + 2
            rect = rect.union(CGRect(x: CGFloat(stamp.x) - r, y: CGFloat(stamp.y) - r, width: r * 2, height: r * 2))
        }
        return rect
    }

    private func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }
    private func quad(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u * u * p0.x + 2 * u * t * p1.x + t * t * p2.x, y: u * u * p0.y + 2 * u * t * p1.y + t * t * p2.y)
    }
}
