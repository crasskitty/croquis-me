import CoreGraphics
import Foundation
import simd

/// Finger smudge on one layer. The brush picks up the color under it and lays that color back down as it moves.
/// Holds the whole layer so a stroke can be undone as one rectangle. Pure Swift, no GPU.
struct SmudgeBuffer {
    private(set) var pixels: [UInt8]
    let width: Int
    let height: Int
    private var lastPoints: [CGPoint] = []
    /// Color currently on each finger, premultiplied 0...255. One entry per point, including mirror copies.
    private var carried: [SIMD4<Float>] = []
    /// Pixels written since the last upload.
    private(set) var dirty = CGRect.null
    /// Everything this stroke has touched.
    private(set) var changed = CGRect.null

    init(pixels: [UInt8], width: Int, height: Int) {
        self.pixels = pixels
        self.width = width
        self.height = height
    }

    /// The first call plants the fingers and picks up whatever is under them.
    /// Later calls smear from the previous points. `points[0]` is the real finger; the rest are mirror copies.
    mutating func move(to points: [CGPoint], radius: CGFloat, strength: CGFloat, alphaLocked: Bool) {
        guard !points.isEmpty else { return }
        let radius = max(radius, 0.5)
        let strength = min(max(strength, 0), 1)
        if lastPoints.count != points.count {
            lastPoints = points
            carried = points.map { average(at: $0, radius: max(radius * 0.45, 1)) }
            return
        }
        guard strength > 0 else { return }
        var moved = false
        for index in points.indices {
            if smear(from: lastPoints[index], to: points[index], finger: index, radius: radius, strength: strength, alphaLocked: alphaLocked) {
                moved = true
            }
        }
        // Keep the old point when the finger barely moved, so short events add up.
        if moved { lastPoints = points }
    }

    mutating func takeDirty() -> CGRect {
        defer { dirty = .null }
        return dirty
    }

    private mutating func smear(from: CGPoint, to: CGPoint, finger: Int, radius: CGFloat, strength: CGFloat, alphaLocked: Bool) -> Bool {
        let dx = to.x - from.x, dy = to.y - from.y
        let distance = hypot(dx, dy)
        guard distance >= 0.35 else { return false }
        let step = max(1, radius * 0.3)
        let count = max(1, Int(ceil(distance / step)))
        let pickup = Float(min(max(strength * 0.55, 0.15), 0.85))
        for index in 1...count {
            let t = CGFloat(index) / CGFloat(count)
            let point = CGPoint(x: from.x + dx * t, y: from.y + dy * t)
            // Lay down what the finger is already holding, then pick up the result, so an empty
            // canvas does not wash the color off before it is painted.
            stamp(carried[finger], at: point, radius: radius, strength: strength, alphaLocked: alphaLocked)
            let under = average(at: point, radius: max(radius * 0.45, 1))
            carried[finger] = carried[finger] * (1 - pickup) + under * pickup
        }
        return true
    }

    /// Center-weighted average of the premultiplied pixels under the finger.
    private func average(at center: CGPoint, radius: CGFloat) -> SIMD4<Float> {
        let reach = Int(ceil(radius))
        let minX = max(0, Int(floor(center.x)) - reach)
        let maxX = min(width - 1, Int(ceil(center.x)) + reach)
        let minY = max(0, Int(floor(center.y)) - reach)
        let maxY = min(height - 1, Int(ceil(center.y)) + reach)
        guard minX <= maxX, minY <= maxY else { return .zero }
        var sum = SIMD4<Float>(repeating: 0)
        var weight: Float = 0
        let radius2 = radius * radius
        for y in minY...maxY {
            for x in minX...maxX {
                let ox = CGFloat(x) + 0.5 - center.x
                let oy = CGFloat(y) + 0.5 - center.y
                let d2 = ox * ox + oy * oy
                if d2 >= radius2 { continue }
                let t = Float(1 - sqrt(d2) / radius)
                let w = t * t
                let i = (y * width + x) * 4
                sum += SIMD4(Float(pixels[i]), Float(pixels[i + 1]), Float(pixels[i + 2]), Float(pixels[i + 3])) * w
                weight += w
            }
        }
        guard weight > 0.001 else { return .zero }
        return sum / weight
    }

    private mutating func stamp(_ color: SIMD4<Float>, at center: CGPoint, radius: CGFloat, strength: CGFloat, alphaLocked: Bool) {
        let reach = Int(ceil(radius))
        let minX = max(0, Int(floor(center.x)) - reach)
        let maxX = min(width - 1, Int(ceil(center.x)) + reach)
        let minY = max(0, Int(floor(center.y)) - reach)
        let maxY = min(height - 1, Int(ceil(center.y)) + reach)
        guard minX <= maxX, minY <= maxY else { return }
        var wrote = false
        let radius2 = radius * radius
        for y in minY...maxY {
            for x in minX...maxX {
                let ox = CGFloat(x) + 0.5 - center.x
                let oy = CGFloat(y) + 0.5 - center.y
                let d2 = ox * ox + oy * oy
                if d2 >= radius2 { continue }
                let i = (y * width + x) * 4
                let destA = pixels[i + 3]
                if alphaLocked && destA == 0 { continue }
                let t = Float(1 - sqrt(d2) / radius)
                let falloff = Float(strength) * t * t * (3 - 2 * t)
                // A finger that picked up nothing must not erase. `color` is premultiplied.
                let cover = falloff * min(color.w / 255, 1)
                if cover <= 0.001 { continue }
                let laid = color * (cover / max(color.w / 255, 0.001))
                let dest = SIMD4<Float>(Float(pixels[i]), Float(pixels[i + 1]), Float(pixels[i + 2]), Float(pixels[i + 3]))
                var mixed = laid + dest * (1 - cover)
                if alphaLocked {
                    let destAF = Float(destA)
                    let scale = destAF / max(mixed.w, 0.001)
                    mixed = SIMD4(min(mixed.x * scale, destAF), min(mixed.y * scale, destAF), min(mixed.z * scale, destAF), destAF)
                }
                let bytes = (
                    UInt8(min(max(mixed.x, 0), 255)),
                    UInt8(min(max(mixed.y, 0), 255)),
                    UInt8(min(max(mixed.z, 0), 255)),
                    UInt8(min(max(mixed.w, 0), 255)))
                if pixels[i] == bytes.0 && pixels[i + 1] == bytes.1 && pixels[i + 2] == bytes.2 && pixels[i + 3] == bytes.3 { continue }
                pixels[i] = bytes.0
                pixels[i + 1] = bytes.1
                pixels[i + 2] = bytes.2
                pixels[i + 3] = bytes.3
                wrote = true
            }
        }
        if wrote { note(CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)) }
    }

    private mutating func note(_ rect: CGRect) {
        dirty = dirty.isNull ? rect : dirty.union(rect)
        changed = changed.isNull ? rect : changed.union(rect)
    }
}
