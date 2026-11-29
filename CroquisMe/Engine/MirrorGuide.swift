import CoreGraphics
import Foundation

/// Which way a stroke is repeated while mirror is on.
enum MirrorAxis: String, CaseIterable, Identifiable {
    case vertical, horizontal, both
    var id: String { rawValue }
    var label: String {
        switch self {
        case .vertical: return "Vertical"
        case .horizontal: return "Horizontal"
        case .both: return "Both"
        }
    }
}

/// What the user grabbed when dragging the guide.
enum MirrorHandle {
    case vertical, horizontal, both
}

/// A symmetry guide in canvas pixels. The original stroke is kept; this produces the reflected copies.
/// Reflection of a stamp also flips the tip (see `Stamp.flip`) so a chisel or texture mirrors, not just its center.
struct MirrorGuide: Equatable {
    var enabled = false
    var axis: MirrorAxis = .vertical
    /// When true the axis stays put. A touch on the dashed line draws instead of dragging it.
    var locked = false
    /// X of the left-right axis.
    var verticalX: CGFloat
    /// Y of the top-bottom axis.
    var horizontalY: CGFloat

    var mirrorsVertically: Bool { axis != .horizontal }
    var mirrorsHorizontally: Bool { axis != .vertical }

    /// Toolbar icon for the current axis.
    var symbolName: String {
        switch axis {
        case .vertical: return "rectangle.split.2x1"
        case .horizontal: return "rectangle.split.1x2"
        case .both: return "square.grid.2x2"
        }
    }

    /// Handle that slides the vertical line, parked in the top margin so it stays off the figure.
    var verticalHandle: CGPoint { CGPoint(x: verticalX, y: 48) }
    /// Handle that slides the horizontal line, parked in the left margin.
    var horizontalHandle: CGPoint { CGPoint(x: 48, y: horizontalY) }

    static func centered(width: CGFloat = CGFloat(StudioDocument.canvasWidth), height: CGFloat = CGFloat(StudioDocument.canvasHeight)) -> MirrorGuide {
        MirrorGuide(verticalX: width / 2, horizontalY: height / 2)
    }

    mutating func move(_ handle: MirrorHandle, to point: CGPoint, width: CGFloat, height: CGFloat) {
        guard !locked else { return }
        switch handle {
        case .vertical:
            verticalX = min(max(point.x, 0), width)
        case .horizontal:
            horizontalY = min(max(point.y, 0), height)
        case .both:
            verticalX = min(max(point.x, 0), width)
            horizontalY = min(max(point.y, 0), height)
        }
    }

    /// The grab under this touch, or nil when mirror is off, the line is locked, or the touch misses.
    /// The handle is a larger target than the dashed line. `point` is in canvas pixels; `viewPoint` is in the canvas view.
    func dragHandle(atCanvas point: CGPoint, viewPoint: CGPoint, transform: CGAffineTransform) -> MirrorHandle? {
        guard enabled, !locked else { return nil }
        let scale = max(hypot(transform.a, transform.b), 0.0001)
        let lineSlop = 8 / scale
        func nearHandle(_ handle: CGPoint) -> Bool {
            let view = handle.applying(transform)
            return hypot(view.x - viewPoint.x, view.y - viewPoint.y) <= 26
        }
        let nearVertical = mirrorsVertically && (nearHandle(verticalHandle) || abs(point.x - verticalX) <= lineSlop)
        let nearHorizontal = mirrorsHorizontally && (nearHandle(horizontalHandle) || abs(point.y - horizontalY) <= lineSlop)
        if nearVertical && nearHorizontal { return .both }
        if nearVertical { return .vertical }
        if nearHorizontal { return .horizontal }
        return nil
    }

    /// The original stamps plus their reflections. Unchanged when mirror is off.
    func expand(_ stamps: [Stamp]) -> [Stamp] {
        let extra = reflectedStamps(of: stamps)
        return extra.isEmpty ? stamps : stamps + extra
    }

    /// Undo rect covering the stroke and every reflection.
    func expand(_ bounds: CGRect) -> CGRect {
        guard enabled, !bounds.isNull, !bounds.isInfinite else { return bounds }
        var result = bounds
        if mirrorsVertically { result = result.union(reflectX(bounds)) }
        if mirrorsHorizontally { result = result.union(reflectY(bounds)) }
        if axis == .both { result = result.union(reflectX(reflectY(bounds))) }
        return result
    }

    /// The other places a tap (fill, smudge) should repeat. The original point is not included.
    func reflectedPoints(of point: CGPoint) -> [CGPoint] {
        guard enabled else { return [] }
        var points: [CGPoint] = []
        func add(_ candidate: CGPoint) {
            if hypot(candidate.x - point.x, candidate.y - point.y) < 0.5 { return }
            if points.contains(where: { hypot($0.x - candidate.x, $0.y - candidate.y) < 0.5 }) { return }
            points.append(candidate)
        }
        if mirrorsVertically { add(CGPoint(x: 2 * verticalX - point.x, y: point.y)) }
        if mirrorsHorizontally { add(CGPoint(x: point.x, y: 2 * horizontalY - point.y)) }
        if axis == .both { add(CGPoint(x: 2 * verticalX - point.x, y: 2 * horizontalY - point.y)) }
        return points
    }

    func reflectedStamps(of stamps: [Stamp]) -> [Stamp] {
        guard enabled else { return [] }
        var reflected: [Stamp] = []
        reflected.reserveCapacity(stamps.count * (axis == .both ? 3 : 1))
        for stamp in stamps {
            var batch: [Stamp] = []
            func add(_ copy: Stamp) {
                if abs(copy.x - stamp.x) < 0.5 && abs(copy.y - stamp.y) < 0.5 { return }
                if batch.contains(where: { abs($0.x - copy.x) < 0.5 && abs($0.y - copy.y) < 0.5 }) { return }
                batch.append(copy)
            }
            if mirrorsVertically { add(reflectVertical(stamp)) }
            if mirrorsHorizontally { add(reflectHorizontal(stamp)) }
            if axis == .both { add(reflectBoth(stamp)) }
            reflected.append(contentsOf: batch)
        }
        return reflected
    }

    /// Across a vertical axis: x flips, the tip's rotation negates, and the tip flips left-right.
    private func reflectVertical(_ stamp: Stamp) -> Stamp {
        var copy = stamp
        copy.x = Float(2 * verticalX) - stamp.x
        copy.angle = -stamp.angle
        copy.flip = 1
        return copy
    }

    /// Across a horizontal axis: y flips, rotation negates, and the tip flips top-bottom.
    private func reflectHorizontal(_ stamp: Stamp) -> Stamp {
        var copy = stamp
        copy.y = Float(2 * horizontalY) - stamp.y
        copy.angle = -stamp.angle
        copy.flip = 2
        return copy
    }

    /// Both axes is a half turn around their crossing, so the tip is not mirrored.
    private func reflectBoth(_ stamp: Stamp) -> Stamp {
        var copy = stamp
        copy.x = Float(2 * verticalX) - stamp.x
        copy.y = Float(2 * horizontalY) - stamp.y
        copy.angle = stamp.angle + .pi
        copy.flip = 0
        return copy
    }

    private func reflectX(_ rect: CGRect) -> CGRect {
        let x0 = 2 * verticalX - rect.maxX
        let x1 = 2 * verticalX - rect.minX
        return CGRect(x: min(x0, x1), y: rect.minY, width: abs(x1 - x0), height: rect.height)
    }

    private func reflectY(_ rect: CGRect) -> CGRect {
        let y0 = 2 * horizontalY - rect.maxY
        let y1 = 2 * horizontalY - rect.minY
        return CGRect(x: rect.minX, y: min(y0, y1), width: rect.width, height: abs(y1 - y0))
    }
}
