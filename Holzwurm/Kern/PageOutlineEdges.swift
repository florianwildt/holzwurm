import CoreGraphics
import Foundation

/// Farbwerte eines Bildes zum Abtasten der Papierkante entlang eines gewölbten Umrisses.
struct EdgeBitmap: Sendable {
    let width: Int, height: Int
    private let pixels: [UInt8]
    /// Summe der drei Farben je Bildpunkt; die Stapelsuche liest sie millionenfach.
    private let sums: [UInt16]

    init?(_ image: CGImage) {
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = data.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        width = w; height = h; pixels = data
        sums = data.withUnsafeBufferPointer { p in (0..<w * h).map { UInt16(p[4 * $0]) + UInt16(p[4 * $0 + 1]) + UInt16(p[4 * $0 + 2]) } }
    }

    func color(_ x: CGFloat, _ y: CGFloat) -> SIMD3<Float> {
        let i = (min(max(Int(y), 0), height - 1) * width + min(max(Int(x), 0), width - 1)) * 4
        return SIMD3(Float(pixels[i]), Float(pixels[i + 1]), Float(pixels[i + 2]))
    }

    /// Helligkeit entlang einer Strecke: Summe über `count` Punkte im Abstand `step`.
    @inline(__always) func brightness(from p: CGPoint, step: CGPoint, count: Int) -> Float {
        sums.withUnsafeBufferPointer { sums in
            var total = 0, x = Float(p.x), y = Float(p.y)
            let dx = Float(step.x), dy = Float(step.y)
            for _ in 0..<count {
                total += Int(sums[min(max(Int(y), 0), height - 1) * width + min(max(Int(x), 0), width - 1)])
                x += dx; y += dy
            }
            return Float(total)
        }
    }

    struct Fit { var quad: Quad; var support: CGFloat }

    /// Legt jede Seite auf die Papierkante: je Stelle die stärkste Farbkante quer zum Umriss, insgesamt aber ein glatter Verlauf.
    func fitted(_ quad: Quad, reach share: CGFloat = 0.012) -> Fit? {
        let w = CGFloat(width), h = CGFloat(height), stations = 81
        // Auf schmalen Bons liegt die Schrift nah am Rand; dort wird enger gesucht.
        let lengths = (0..<4).map { hypot((quad.corners[$0].x - quad.corners[($0 + 1) % 4].x) * w, (quad.corners[$0].y - quad.corners[($0 + 1) % 4].y) * h) }
        let narrow = min(lengths[0] + lengths[2], lengths[1] + lengths[3]) / 2, reach = max(Int(min(max(w, h) * share, narrow * 0.03)), 4)
        let sign = polarity(quad, distance: CGFloat(reach) + 5)
        let projection = Projection(quad.corners)
        var sides: [[CGPoint]] = [], supports: [CGFloat] = []
        for side in 0..<4 {
            let base = (0..<stations).map { i -> CGPoint in
                let t = CGFloat(i) / CGFloat(stations - 1)
                let p = switch side { case 0: quad.map(t, 0, projection); case 1: quad.map(1, t, projection); case 2: quad.map(1 - t, 1, projection); default: quad.map(0, 1 - t, projection) }
                return CGPoint(x: p.x * w, y: p.y * h)
            }
            let normals = base.indices.map { i -> CGPoint in
                let a = base[max(i - 2, 0)], b = base[min(i + 2, stations - 1)], length = max(hypot(b.x - a.x, b.y - a.y), 0.001)
                return CGPoint(x: (b.y - a.y) / length, y: -(b.x - a.x) / length)
            }
            // Farbunterschied zwischen innen und außen für jede Verschiebung, über die Nachbarschaft gemittelt.
            let span = 2 * reach + 1, pad = 5
            var strengths = [[Float]](repeating: [Float](repeating: 0, count: span), count: stations)
            for i in 0..<stations {
                var profile = [SIMD3<Float>](repeating: .zero, count: span + 2 * pad), hits: Float = 0
                for part in -2...2 {
                    let position = min(max(CGFloat(i) + CGFloat(part) * 0.3, 0), CGFloat(stations - 1)), k = min(Int(position), stations - 2), f = position - CGFloat(k)
                    let x = base[k].x + (base[k + 1].x - base[k].x) * f, y = base[k].y + (base[k + 1].y - base[k].y) * f
                    for o in profile.indices { let d = CGFloat(o - reach - pad); profile[o] += color(x + normals[i].x * d, y + normals[i].y * d) }
                    hits += 1
                }
                for o in 0..<span {
                    let c = o + pad
                    let inner = (profile[c - 1] + profile[c - 2] + profile[c - 3]) / (3 * hits), outer = (profile[c + 1] + profile[c + 2] + profile[c + 3]) / (3 * hits)
                    let difference = inner - outer
                    // Schrift am Rand springt in die Gegenrichtung (innen dunkel, außen Papier) und zählt kaum.
                    let direction = difference.sum() * sign
                    strengths[i][o] = (difference * difference).sum().squareRoot() / 1.732 * (direction < 0 ? 0.25 : 1)
                }
            }
            // Bester glatter Verlauf über alle Stellen.
            var cost = [Float](repeating: 0, count: span), back = [[Int]]()
            func local(_ i: Int, _ o: Int) -> Float { let d = Float(o - reach) / Float(reach); return -min(strengths[i][o], 45) / 45 * 1.0 + 0.35 * d * d }
            for o in 0..<span { cost[o] = local(0, o) }
            for i in 1..<stations {
                var next = [Float](repeating: 0, count: span), from = [Int](repeating: 0, count: span)
                for o in 0..<span {
                    var best = Float.infinity, chosen = o
                    for step in -2...2 where o + step >= 0 && o + step < span {
                        let value = cost[o + step] + 0.06 * Float(step * step)
                        if value < best { best = value; chosen = o + step }
                    }
                    next[o] = best + local(i, o); from[o] = chosen
                }
                cost = next; back.append(from)
            }
            var path = [Int](repeating: 0, count: stations)
            path[stations - 1] = cost.indices.min { cost[$0] < cost[$1] }!
            for i in stride(from: stations - 1, to: 0, by: -1) { path[i - 1] = back[i - 1][path[i]] }
            var total: CGFloat = 0
            for i in 3..<stations - 3 {
                // Am Bildrand ist keine Papierkante zu sehen; das spricht weder für noch gegen den Umriss.
                let p = base[i], atEdge = min(p.x, p.y, w - p.x, h - p.y) < max(w, h) * 0.008
                total += atEdge ? 0.7 : CGFloat(min(strengths[i][path[i]], 24)) / 24
            }
            supports.append(total / CGFloat(stations - 6))
            sides.append(base.indices.map { i in
                let d = CGFloat(path[i] - reach) + 0.5
                return CGPoint(x: base[i].x + normals[i].x * d, y: base[i].y + normals[i].y * d)
            })
        }
        guard let result = Self.joined(sides, around: quad, within: CGFloat(reach) * 1.6, width: w, height: h) else { return nil }
        return Fit(quad: result, support: (supports.reduce(0, +) / 4 + supports.min()!) / 2)
    }

    /// Der gefundene Verlauf liegt oft ein bis drei Pixel neben dem Papier, denn eine kräftige Kante wirkt über mehrere Pixel gleich stark.
    /// Rückt jede Seite so weit nach innen, dass kein Untergrund als dunkler Saum mitkommt; nach außen verschiebt sich nichts.
    func trimmed(_ quad: Quad) -> Quad {
        let w = CGFloat(width), h = CGFloat(height), stations = 81, projection = Projection(quad.corners), scale = max(w, h) / 1600
        var moved = false
        let sides = (0..<4).map { side -> [CGPoint] in
            let base = (0..<stations).map { i -> CGPoint in
                let t = CGFloat(i) / CGFloat(stations - 1)
                let p = switch side { case 0: quad.map(t, 0, projection); case 1: quad.map(1, t, projection); case 2: quad.map(1 - t, 1, projection); default: quad.map(0, 1 - t, projection) }
                return CGPoint(x: p.x * w, y: p.y * h)
            }
            let normals = base.indices.map { i -> CGPoint in
                let a = base[max(i - 2, 0)], b = base[min(i + 2, stations - 1)], length = max(hypot(b.x - a.x, b.y - a.y), 0.001)
                return CGPoint(x: (b.y - a.y) / length, y: -(b.x - a.x) / length)
            }
            let shifts = base.indices.map { i -> CGFloat? in
                let c = base[i], n = normals[i]
                func bright(_ d: CGFloat) -> Float {
                    var sum: Float = 0
                    for t in -3...3 { sum += color(c.x + n.x * d - n.y * CGFloat(t) * 1.5, c.y + n.y * d + n.x * CGFloat(t) * 1.5).sum() }
                    return sum / 21
                }
                let profile = (0...28).map { bright((CGFloat($0) / 2 - 9) * scale) }
                let paper = profile[0...8].sorted()[5], outside = profile[21...28].sorted()[3]
                // Hebt sich der Untergrund kaum ab, gibt es keinen Saum und keine sichere Kante.
                guard paper - outside > 25, let edge = profile.indices.first(where: { $0 > 6 && paper - profile[$0] > 0.2 * (paper - outside) && paper - profile[min($0 + 3, 28)] > 0.5 * (paper - outside) }) else { return nil }
                return min((CGFloat(edge) / 2 - 9 - 0.5) * scale, 0)
            }
            guard shifts.compactMap({ $0 }).count > stations / 2 else { return base }
            moved = true
            // Neben einer umgeknickten Ecke fehlt Papier; dort rückt die Seite kaum weiter ein als sonst.
            let usual = shifts.compactMap { $0 }.sorted(), deepest = usual[usual.count / 2] - scale
            // Einzelne Ausreißer durch Schrift oder Schmutz am Rand fallen durch den Median der Nachbarn heraus.
            let calm = shifts.indices.map { i -> CGFloat in
                let near = shifts[max(i - 5, 0)...min(i + 5, stations - 1)].compactMap { $0 }.sorted()
                return near.isEmpty ? 0 : max(near[near.count / 2], deepest)
            }
            return base.indices.map { i in
                let part = calm[max(i - 2, 0)...min(i + 2, stations - 1)], d = part.reduce(0, +) / CGFloat(part.count)
                return CGPoint(x: base[i].x + normals[i].x * d, y: base[i].y + normals[i].y * d)
            }
        }
        return moved ? Self.joined(sides, around: quad, within: 12 * scale, width: w, height: h) ?? quad : quad
    }

    /// Verbindet vier Seitenverläufe zu einem Umriss. `limit`: So weit darf eine Ecke höchstens von der bisherigen abrücken.
    private static func joined(_ sides: [[CGPoint]], around quad: Quad, within limit: CGFloat, width w: CGFloat, height h: CGFloat) -> Quad? {
        let stations = sides[0].count
        // Ecken dort, wo sich die Verlängerungen benachbarter Seiten schneiden.
        var corners: [CGPoint] = []
        for corner in 0..<4 {
            let old = CGPoint(x: quad.corners[corner].x * w, y: quad.corners[corner].y * h)
            let before = line(sides[(corner + 3) % 4], from: stations - 12, to: stations - 3), after = line(sides[corner], from: 2, to: 11)
            var point = old
            if let hit = intersection(before, after), hypot(hit.x - old.x, hit.y - old.y) < limit { point = hit }
            corners.append(CGPoint(x: min(max(point.x / w, 0), 1), y: min(max(point.y / h, 0), 1)))
        }
        var result = Quad(corners: corners)
        guard result.isConvex else { return nil }
        let normalized = (0..<4).map { side in
            [corners[side]] + sides[side][3..<stations - 3].map { CGPoint(x: min(max($0.x / w, 0), 1), y: min(max($0.y / h, 0), 1)) } + [corners[(side + 1) % 4]]
        }
        result.bends = PageOutline.bends(for: result, sides: normalized)
        return result
    }

    /// Verlängert an jeder Ecke probeweise eine der beiden Seiten aus ihrem sicheren Teil. Liefert die Fassung mit der deutlichsten
    /// Papierkante und den Gewinn gegenüber dem Ausgangswert; nil, wenn keine besser ist.
    func straightened(_ quad: Quad) -> (quad: Quad, corner: Int, gain: CGFloat)? {
        func value(_ fit: Fit) -> CGFloat { fit.support - 1.5 * max(PageOutline.step(fit.quad) - 0.05, 0) }
        guard let original = fitted(quad).map(value) else { return nil }
        var best: (quad: Quad, corner: Int, gain: CGFloat)?
        for corner in 0..<4 { for atEnd in [true, false] { for share: CGFloat in [0.15, 0.3, 0.45] {
            guard let other = quad.extended(corner, atEnd: atEnd, share: share), let fit = fitted(other) else { continue }
            let gain = value(fit) - original
            if gain > best?.gain ?? 0 { best = (fit.quad, corner, gain) }
        } } }
        return best
    }

    /// 1, wenn das Blatt heller ist als seine Umgebung, sonst -1. Verglichen werden die helleren Werte, damit Schrift nicht stört.
    private func polarity(_ quad: Quad, distance: CGFloat) -> Float {
        let outline = quad.outline(steps: 24).map { CGPoint(x: $0.x * CGFloat(width), y: $0.y * CGFloat(height)) }
        let points = outline.count > 4 ? outline : (0..<4).flatMap { side in (0..<24).map { let a = outline[side], b = outline[(side + 1) % 4], t = CGFloat($0) / 24; return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) } }
        var votes: Float = 0
        for i in points.indices {
            let a = points[(i + points.count - 1) % points.count], b = points[(i + 1) % points.count], length = max(hypot(b.x - a.x, b.y - a.y), 0.001)
            let n = CGPoint(x: (b.y - a.y) / length, y: -(b.x - a.x) / length)
            func bright(_ side: CGFloat) -> Float { (0..<5).map { color(points[i].x + n.x * side * (distance * (0.6 + CGFloat($0) * 0.25)), points[i].y + n.y * side * (distance * (0.6 + CGFloat($0) * 0.25))).sum() }.sorted()[3] }
            votes += min(max(bright(-1) - bright(1), -90), 90)
        }
        return votes >= 0 ? 1 : -1
    }

    private static func line(_ points: [CGPoint], from: Int, to: Int) -> (CGPoint, CGPoint) {
        let part = points[from...to], n = CGFloat(part.count)
        let mx = part.reduce(0) { $0 + $1.x } / n, my = part.reduce(0) { $0 + $1.y } / n
        var xx: CGFloat = 0, xy: CGFloat = 0, yy: CGFloat = 0
        for p in part { xx += (p.x - mx) * (p.x - mx); xy += (p.x - mx) * (p.y - my); yy += (p.y - my) * (p.y - my) }
        let angle = atan2(2 * xy, xx - yy) / 2
        return (CGPoint(x: mx, y: my), CGPoint(x: mx + cos(angle), y: my + sin(angle)))
    }

    private static func intersection(_ a: (CGPoint, CGPoint), _ b: (CGPoint, CGPoint)) -> CGPoint? {
        let r = CGPoint(x: a.1.x - a.0.x, y: a.1.y - a.0.y), s = CGPoint(x: b.1.x - b.0.x, y: b.1.y - b.0.y), cross = r.x * s.y - r.y * s.x
        guard abs(cross) > 0.15 else { return nil }
        let t = ((b.0.x - a.0.x) * s.y - (b.0.y - a.0.y) * s.x) / cross
        return CGPoint(x: a.0.x + t * r.x, y: a.0.y + t * r.y)
    }
}

private extension Quad {
    /// Ersetzt das Stück einer Seite vor einer Ecke durch die gerade Verlängerung des Rests. `atEnd`: die Seite, die an der Ecke endet.
    func extended(_ corner: Int, atEnd: Bool, share: CGFloat) -> Quad? {
        let steps = 32, projection = Projection(corners), side = atEnd ? (corner + 3) % 4 : corner, neighbour = atEnd ? corner : (corner + 3) % 4
        func point(_ side: Int, _ t: CGFloat) -> CGPoint {
            switch side { case 0: map(t, 0, projection); case 1: map(1, t, projection); case 2: map(1 - t, 1, projection); default: map(0, 1 - t, projection) }
        }
        /// `distance` zählt von der Ecke weg.
        func away(_ side: Int, _ distance: CGFloat) -> CGPoint { point(side, side == corner ? distance : 1 - distance) }
        let a = away(side, share + 0.3), b = away(side, share), c = away(neighbour, 0.35), d = away(neighbour, 0.1)
        let r = CGPoint(x: b.x - a.x, y: b.y - a.y), s = CGPoint(x: d.x - c.x, y: d.y - c.y), cross = r.x * s.y - r.y * s.x
        guard abs(cross) > 0.0001 else { return nil }
        let t = ((c.x - a.x) * s.y - (c.y - a.y) * s.x) / cross, hit = CGPoint(x: a.x + t * r.x, y: a.y + t * r.y)
        guard t > 1, (0...1).contains(hit.x), (0...1).contains(hit.y), hypot(hit.x - corners[corner].x, hit.y - corners[corner].y) < 0.12 else { return nil }
        var result = Quad(corners: corners)
        result.corners[corner] = hit
        guard result.isConvex else { return nil }
        let sides = (0..<4).map { index -> [CGPoint] in
            var points = (0...steps).map { point(index, CGFloat($0) / CGFloat(steps)) }
            if index == corner || index == (corner + 3) % 4 {
                let cut = index == side ? share : 0.1
                points = points.indices.compactMap { let t = CGFloat($0) / CGFloat(steps); return (index == corner ? t : 1 - t) >= cut ? points[$0] : nil }
                if index == corner { points.insert(hit, at: 0) } else { points.append(hit) }
            }
            return points
        }
        result.bends = PageOutline.bends(for: result, sides: sides)
        return result
    }
}
