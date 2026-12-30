import CoreGraphics
import Foundation

/// Verschiebungen in beide Richtungen: `rows` richtet Zeilen aus, `columns` senkrechte Linien und Spalten.
struct PageField: Sendable {
    private var rows: [LineField] = [], columns: [LineField] = []

    func source(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
        // Rückwärts durch die Schritte: Der letzte wurde auf die schon korrigierte Seite angewandt.
        var p = CGPoint(x: u, y: v)
        for field in columns.reversed() { p.x += field.offset(p.y, p.x) }
        for field in rows.reversed() { p.y += field.offset(p.x, p.y) }
        return p
    }

    init?(_ page: CGImage) {
        let width = 720, height = min(max(Int((720 * CGFloat(page.height) / CGFloat(page.width)).rounded()), 200), 5000)
        guard let small = ImageTools.resized(page, width: width, height: height, gray: true), let data = small.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return nil }
        var original = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height { for x in 0..<width { original[y * width + x] = bytes[y * small.bytesPerRow + x] } }
        var current = original
        for _ in 0..<2 {
            guard let field = LineField(current, width: width, height: height, similarity: 0.5) else { break }
            rows.append(field)
            current = shifted(original, width, height)
        }
        for _ in 0..<2 {
            var turned = [UInt8](repeating: 0, count: width * height)
            for y in 0..<height { for x in 0..<width { turned[x * height + y] = current[y * width + x] } }
            guard let field = LineField(turned, width: height, height: width, similarity: 0.72) else { break }
            columns.append(field)
            current = shifted(original, width, height)
        }
        if rows.isEmpty, columns.isEmpty { return nil }
    }

    private func shifted(_ image: [UInt8], _ width: Int, _ height: Int) -> [UInt8] {
        var result = image
        let cell = 12, columns = width / cell + 2, rows = height / cell + 2
        let nodes = (0..<rows * columns).map { i in source(CGFloat(i % columns * cell) / CGFloat(width), CGFloat(i / columns * cell) / CGFloat(height)) }
        for y in 0..<height { for x in 0..<width {
            let i = y / cell * columns + x / cell, fx = CGFloat(x % cell) / CGFloat(cell), fy = CGFloat(y % cell) / CGFloat(cell)
            let a = nodes[i], b = nodes[i + 1], c = nodes[i + columns], d = nodes[i + columns + 1]
            let sx = (a.x * (1 - fx) + b.x * fx) * (1 - fy) + (c.x * (1 - fx) + d.x * fx) * fy, sy = (a.y * (1 - fx) + b.y * fx) * (1 - fy) + (c.y * (1 - fx) + d.y * fx) * fy
            result[y * width + x] = image[min(max(Int(sy * CGFloat(height) + 0.5), 0), height - 1) * width + min(max(Int(sx * CGFloat(width) + 0.5), 0), width - 1)]
        } }
        return result
    }
}

/// Restliche Wellen im Inneren einer Seite. Zeilen und Linien verraten sie: Nebeneinanderliegende Streifen werden so
/// gegeneinander verschoben, dass die Schrift waagerecht durchläuft.
struct LineField: Sendable {
    fileprivate(set) var columns = 0, rows = 0
    /// Senkrechte Verschiebung als Anteil der Seitenhöhe, zeilenweise.
    fileprivate(set) var values: [Float] = []

    func offset(_ u: CGFloat, _ v: CGFloat) -> CGFloat {
        guard columns > 1, rows > 1 else { return 0 }
        let x = min(max(Float(u) * Float(columns) - 0.5, 0), Float(columns - 1)), y = min(max(Float(v), 0), 1) * Float(rows - 1)
        let i = min(Int(x), columns - 2), j = min(Int(y), rows - 2), fx = x - Float(i), fy = y - Float(j)
        let top = values[j * columns + i] * (1 - fx) + values[j * columns + i + 1] * fx
        let bottom = values[(j + 1) * columns + i] * (1 - fx) + values[(j + 1) * columns + i + 1] * fx
        return CGFloat(top * (1 - fy) + bottom * fy)
    }

    /// Nil, wenn die Zeilen schon gerade sind oder zu wenig Schrift da ist. `bytes`: Grauwerte der bereits am Umriss geglätteten Seite.
    init?(_ bytes: [UInt8], width: Int, height: Int, similarity: Float) {
        let rowBytes = width, strips = max(width / 24, 8), stripWidth = width / strips
        guard height > 120 else { return nil }
        // Tintenmenge je Streifen und Zeile, ohne den langsamen Helligkeitsverlauf.
        var profiles = [[Float]](repeating: [Float](repeating: 0, count: height), count: strips)
        for y in 0..<height { for k in 0..<strips {
            var sum = 0
            for x in k * stripWidth..<(k + 1) * stripWidth { sum += Int(bytes[y * rowBytes + x]) }
            profiles[k][y] = Float(sum) / Float(stripWidth)
        } }
        for k in 0..<strips { profiles[k] = Self.detail(profiles[k]) }

        let spacing = 12, window = 26, reach = 7, nodes = height / spacing + 1
        nonisolated(unsafe) var shift = [Float](repeating: 0, count: (strips - 1) * nodes), weight = shift
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: strips - 1) { [profiles, lock] k in
            let a = profiles[k], b = profiles[k + 1]
            var shifts = [Float](repeating: 0, count: nodes), weights = shifts
            for j in 0..<nodes {
                let center = j * spacing, from = max(center - window, reach + 1), to = min(center + window, height - reach - 2)
                guard to - from > window else { continue }
                var energy: Float = 0
                for y in from...to { energy += a[y] * a[y] }
                guard energy > Float(to - from) * 9 else { continue }
                var scores = [Float](repeating: 0, count: 2 * reach + 1)
                for s in -reach...reach {
                    var product: Float = 0, other: Float = 0
                    for y in from...to { product += a[y] * b[y + s]; other += b[y + s] * b[y + s] }
                    scores[s + reach] = other > Float(to - from) * 9 ? product / (energy * other).squareRoot() : 0
                }
                let best = scores.indices.max { scores[$0] < scores[$1] }!
                guard best > 0, best < 2 * reach, scores[best] > similarity else { continue }
                let l = scores[best - 1], c = scores[best], r = scores[best + 1], bend = l - 2 * c + r
                shifts[j] = Float(best - reach) + (bend < 0 ? 0.5 * (l - r) / bend : 0)
                weights[j] = (c - similarity) / (1 - similarity) + 0.1
            }
            lock.lock(); defer { lock.unlock() }
            for j in 0..<nodes { shift[j * (strips - 1) + k] = shifts[j]; weight[j * (strips - 1) + k] = weights[j] }
        }
        let known = weight.filter { $0 > 0 }.count
        guard known * 12 > weight.count else { return nil }

        // Glattes Feld, das die gemessenen Verschiebungen möglichst gut erklärt.
        var field = [Float](repeating: 0, count: strips * nodes)
        let smoothY: Float = 0.7, smoothX: Float = 0.25, anchor: Float = 0.004
        for round in 0..<260 {
            for j in 0..<nodes { for k in (round % 2 == 0 ? Array(0..<strips) : Array((0..<strips).reversed())) {
                var sum: Float = 0, total = anchor
                func pull(_ value: Float, _ w: Float) { sum += value * w; total += w }
                if k > 0 { let e = j * (strips - 1) + k - 1; pull(field[j * strips + k - 1] + shift[e], weight[e]); pull(field[j * strips + k - 1], 0.02) }
                if k < strips - 1 { let e = j * (strips - 1) + k; pull(field[j * strips + k + 1] - shift[e], weight[e]); pull(field[j * strips + k + 1], 0.02) }
                if k > 0, k < strips - 1 { pull((field[j * strips + k - 1] + field[j * strips + k + 1]) / 2, smoothX) }
                if j > 0 { pull(field[(j - 1) * strips + k], smoothY) }
                if j < nodes - 1 { pull(field[(j + 1) * strips + k], smoothY) }
                // Der Papierrand ist schon gerade.
                if j == 0 || j == nodes - 1 { pull(0, 1) }
                field[j * strips + k] += (sum / total - field[j * strips + k]) * 1.5
            } }
        }
        let limit = Float(width) * 0.05
        guard let largest = field.map(abs).max(), largest > 1, largest.isFinite else { return nil }
        columns = strips; rows = nodes
        values = field.map { min(max($0, -limit), limit) / Float(height) }
    }

    private static func detail(_ profile: [Float]) -> [Float] {
        let n = profile.count, radius = 14
        var sums: [Float] = [0]
        for value in profile { sums.append(sums.last! + value) }
        let flat = profile.indices.map { y -> Float in let a = max(y - radius, 0), b = min(y + radius + 1, n); return (sums[b] - sums[a]) / Float(b - a) - profile[y] }
        return flat.indices.map { (flat[max($0 - 1, 0)] + 2 * flat[$0] + flat[min($0 + 1, n - 1)]) / 4 }
    }
}
