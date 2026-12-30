import CoreGraphics
import Foundation

/// Glättet eine gewölbte Seite: Jeder Punkt der fertigen Seite holt seine Farbe von der zugehörigen Stelle im Foto.
enum PageWarp {
    /// Erst am Umriss glätten, dann die restlichen Wellen anhand der Zeilen bestimmen und alles in einem Zug abtasten.
    static func flattened(_ image: CGImage, _ quad: Quad) -> CGImage? {
        flattened(image, quad, field: lines(image, quad))
    }

    static func lines(_ image: CGImage, _ quad: Quad) -> PageField? {
        flattened(ImageTools.scaled(image, maxDimension: 1600), quad, field: nil).flatMap { PageField($0) }
    }

    private static func flattened(_ image: CGImage, _ quad: Quad, field: PageField?) -> CGImage? {
        let sw = image.width, sh = image.height, w = CGFloat(sw), h = CGFloat(sh)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.noneSkipLast.rawValue
        // Größe aus den Längen der gewölbten Ränder, damit nichts gestaucht wird.
        let outline = quad.outline(steps: 32, always: true)
        func length(_ side: Int) -> CGFloat {
            (0..<32).reduce(0) { let a = outline[side * 32 + $1], b = outline[(side * 32 + $1 + 1) % outline.count]; return $0 + hypot((b.x - a.x) * w, (b.y - a.y) * h) }
        }
        // Schräg fotografiert erscheint eine Richtung verkürzt; sie wird gestreckt, die andere behält ihre Auflösung.
        func chord(_ side: Int) -> CGFloat { let a = quad.corners[side], b = quad.corners[(side + 1) % 4]; return max(hypot((b.x - a.x) * w, (b.y - a.y) * h), 1) }
        let across = max(length(0), length(2)), down = max(length(1), length(3))
        let bow = (length(1) + length(3)) / (chord(1) + chord(3)) * (chord(0) + chord(2)) / (length(0) + length(2))
        let ratio = min(max(Projection(quad.corners).steepness(width: w, height: h) * bow, down / across / 1.8), down / across * 1.8)
        let width = Int(max(across, down / ratio).rounded()), height = Int(max(down, across * ratio).rounded())
        guard width > 8, height > 8, width <= 12000, height <= 12000,
              let input = CGContext(data: nil, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: sw * 4, space: space, bitmapInfo: info),
              let output = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info) else { return nil }
        input.draw(image, in: CGRect(x: 0, y: 0, width: sw, height: sh))
        guard let from = input.data, let to = output.data else { return nil }
        nonisolated(unsafe) let source = from.assumingMemoryBound(to: UInt8.self), target = to.assumingMemoryBound(to: UInt8.self)
        // Die Zuordnung ist glatt; ein grobes Gitter genügt und dazwischen wird linear gerechnet.
        let cell = 16, columns = width / cell + 2, rows = height / cell + 2, projection = Projection(quad.corners)
        var grid = [SIMD2<Float>](repeating: .zero, count: columns * rows)
        for r in 0..<rows { for c in 0..<columns {
            let u = (CGFloat(c * cell) + 0.5) / CGFloat(width), v = (CGFloat(r * cell) + 0.5) / CGFloat(height)
            let source = field?.source(u, v) ?? CGPoint(x: u, y: v), p = quad.map(source.x, source.y, projection)
            grid[r * columns + c] = SIMD2(Float(p.x * w - 0.5), Float(p.y * h - 0.5))
        } }
        let nodes = grid, limit = SIMD2(Float(sw - 1), Float(sh - 1))
        DispatchQueue.concurrentPerform(iterations: rows) { band in
            for y in min(band * cell, height)..<min((band + 1) * cell, height) {
                let fy = Float(y - band * cell) / Float(cell)
                var o = y * width * 4
                for c in 0..<columns - 1 {
                    let top = band * columns + c, bottom = min(band + 1, rows - 1) * columns + c
                    let start = nodes[top] + (nodes[bottom] - nodes[top]) * fy, end = nodes[top + 1] + (nodes[bottom + 1] - nodes[top + 1]) * fy
                    let step = (end - start) / Float(cell)
                    var p = start
                    for _ in c * cell..<max(min((c + 1) * cell, width), c * cell) {
                        let q = simd_clamp2(p, limit), x0 = Int(q.x), y0 = Int(q.y), x1 = min(x0 + 1, sw - 1), y1 = min(y0 + 1, sh - 1)
                        let ax = Int32((q.x - Float(x0)) * 256), ay = Int32((q.y - Float(y0)) * 256)
                        let a = (y0 * sw + x0) * 4, b = (y0 * sw + x1) * 4, d = (y1 * sw + x0) * 4, e = (y1 * sw + x1) * 4
                        for k in 0..<3 {
                            let upper = Int32(source[a + k]) * (256 - ax) + Int32(source[b + k]) * ax, lower = Int32(source[d + k]) * (256 - ax) + Int32(source[e + k]) * ax
                            target[o + k] = UInt8((upper * (256 - ay) + lower * ay + 32768) >> 16)
                        }
                        target[o + 3] = 255
                        o += 4; p += step
                    }
                }
            }
        }
        return output.makeImage()
    }

    @inline(__always) private static func simd_clamp2(_ p: SIMD2<Float>, _ limit: SIMD2<Float>) -> SIMD2<Float> { p.clamped(lowerBound: .zero, upperBound: limit) }
}
