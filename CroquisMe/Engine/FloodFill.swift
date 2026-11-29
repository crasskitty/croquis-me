import CoreGraphics
import Foundation

/// Bucket fill on one layer's premultiplied RGBA8 buffer. Pure Swift so it can be tested without the GPU.
enum FloodFill {
    /// How far a channel (0...255) may differ from the tapped pixel and still be filled.
    static let defaultTolerance = 28

    struct Pixel: Equatable {
        var r, g, b, a: UInt8
    }

    static func pixel(_ pixels: [UInt8], _ width: Int, _ x: Int, _ y: Int) -> Pixel {
        let i = (y * width + x) * 4
        return Pixel(r: pixels[i], g: pixels[i + 1], b: pixels[i + 2], a: pixels[i + 3])
    }

    /// Fills the connected region around `(x, y)`. Returns the changed rectangle, or nil if nothing changed.
    /// `straight` is straight (not premultiplied) RGBA. Alpha lock keeps each pixel's alpha and skips clear pixels.
    static func fill(_ pixels: inout [UInt8], width: Int, height: Int, x: Int, y: Int, straight: Pixel, tolerance: Int = defaultTolerance, alphaLocked: Bool) -> CGRect? {
        guard width > 0, height > 0, pixels.count >= width * height * 4, x >= 0, y >= 0, x < width, y < height else { return nil }
        let seed = pixel(pixels, width, x, y)
        if alphaLocked && seed.a == 0 { return nil }
        let paint = premultiplied(straight)
        if !alphaLocked && seed == paint { return nil }

        var seen = [UInt8](repeating: 0, count: width * height)
        var stack: [(Int, Int)] = [(x, y)]
        var minX = width, minY = height, maxX = -1, maxY = -1
        var changed = false
        var steps = 0
        let limit = width * height

        func matches(_ px: Int, _ py: Int) -> Bool {
            let i = (py * width + px) * 4
            return abs(Int(pixels[i]) - Int(seed.r)) <= tolerance
                && abs(Int(pixels[i + 1]) - Int(seed.g)) <= tolerance
                && abs(Int(pixels[i + 2]) - Int(seed.b)) <= tolerance
                && abs(Int(pixels[i + 3]) - Int(seed.a)) <= tolerance
        }

        func paintable(_ px: Int, _ py: Int) -> Bool {
            if seen[py * width + px] != 0 || !matches(px, py) { return false }
            if alphaLocked && pixels[(py * width + px) * 4 + 3] == 0 { return false }
            return true
        }

        while let (sx, sy) = stack.popLast() {
            steps += 1
            if steps > limit * 4 { break }
            guard paintable(sx, sy) else { continue }

            var left = sx
            while left > 0 && paintable(left - 1, sy) { left -= 1 }

            var spanAbove = false
            var spanBelow = false
            var column = left
            while column < width && paintable(column, sy) {
                seen[sy * width + column] = 1
                if write(pixels: &pixels, width: width, x: column, y: sy, straight: straight, solid: paint, alphaLocked: alphaLocked) {
                    changed = true
                }
                minX = min(minX, column)
                maxX = max(maxX, column)
                minY = min(minY, sy)
                maxY = max(maxY, sy)

                if sy > 0 {
                    if paintable(column, sy - 1) {
                        if !spanAbove { stack.append((column, sy - 1)); spanAbove = true }
                    } else { spanAbove = false }
                }
                if sy + 1 < height {
                    if paintable(column, sy + 1) {
                        if !spanBelow { stack.append((column, sy + 1)); spanBelow = true }
                    } else { spanBelow = false }
                }
                column += 1
            }
        }

        guard changed, maxX >= minX, maxY >= minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    private static func write(pixels: inout [UInt8], width: Int, x: Int, y: Int, straight: Pixel, solid: Pixel, alphaLocked: Bool) -> Bool {
        let i = (y * width + x) * 4
        let pr: UInt8, pg: UInt8, pb: UInt8, pa: UInt8
        if alphaLocked {
            let destA = Int(pixels[i + 3])
            guard destA > 0 else { return false }
            let coverage = Int(straight.a) * destA / 255
            pr = UInt8(Int(straight.r) * coverage / 255)
            pg = UInt8(Int(straight.g) * coverage / 255)
            pb = UInt8(Int(straight.b) * coverage / 255)
            pa = pixels[i + 3]
        } else {
            pr = solid.r; pg = solid.g; pb = solid.b; pa = solid.a
        }
        if pixels[i] == pr && pixels[i + 1] == pg && pixels[i + 2] == pb && pixels[i + 3] == pa { return false }
        pixels[i] = pr
        pixels[i + 1] = pg
        pixels[i + 2] = pb
        pixels[i + 3] = pa
        return true
    }

    private static func premultiplied(_ straight: Pixel) -> Pixel {
        let a = Int(straight.a)
        return Pixel(
            r: UInt8(Int(straight.r) * a / 255),
            g: UInt8(Int(straight.g) * a / 255),
            b: UInt8(Int(straight.b) * a / 255),
            a: straight.a)
    }
}
