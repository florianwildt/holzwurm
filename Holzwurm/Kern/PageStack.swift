import CoreGraphics
import Dispatch
import Foundation

/// Liegt eine Seite auf weiteren hellen Blättern, zeigt die Maske den Umriss des ganzen Stapels. Gesucht wird dann das oberste Blatt:
/// Entweder liegen drei seiner Ecken auf dem Umriss und die vierte dort, wo sich zwei schwache Kanten im Inneren treffen,
/// oder seine Kanten umschließen den Text.
enum PageStack {
    /// Nil, wenn der bisherige Umriss schon ein rechtwinkliges Blatt sein kann oder sich kein oberstes Blatt sicher abhebt.
    static func topSheet(_ masks: [PageMask], in edges: EdgeBitmap, lines: PrintedLines, insteadOf quad: Quad) -> Quad? {
        guard isDoubtful(quad, in: edges) else { return nil }
        let w = CGFloat(edges.width), h = CGFloat(edges.height), text = lines.mainText(width: w, height: h)
        // Strenger getrennt nach Richtung fallen Zeilen eines schräg darunter liegenden Blatts heraus.
        let texts = [0.11, 0.05].compactMap { lines.mainText(width: w, height: h, tolerance: $0) }
        let portions = texts.enumerated().filter { $0.offset == 0 || $0.element.lines.count < texts[0].lines.count }.flatMap { _, text in
            text.lines.portions(angle: text.angle, width: w, height: h).map { (points: $0.points(width: w, height: h), angle: text.angle) }
        }
        let around = portions.parallelMap { edges.sheets(around: $0.points, angle: $0.angle) }.flatMap { $0 }
        let corners = masks.map { sheets($0, edges) }, candidates = around + corners.flatMap { $0 }
        let fits = candidates.parallelMap { settled($0, edges) }
        var found: [(quad: Quad, quality: CGFloat)] = [], start = around.count
        for (mask, own) in zip(masks, corners) {
            found += (fits[..<around.count] + fits[start..<start + own.count]).compactMap { best($0, mask) }
            start += own.count
        }
        // Das oberste Blatt liegt im Umriss des Stapels; ragt ein Fund deutlich hinaus, stammt seine Kante vom Untergrund.
        let fitting = found.filter { entry in
            entry.quality > 1.45 && misfit(entry.quad.corners, edges) < 0.08 && PageOutline.step(entry.quad) < 0.04 && entry.quad.area > quad.area * 0.5 && entry.quad.area < quad.area * 1.05 && text?.lines.areCut(by: entry.quad, width: w, height: h) != true
                && text.map { isAligned(entry.quad, with: $0, width: w, height: h) } != false
        }
        // Sind mehrere fast gleich deutlich, ragen die größeren auf ein Blatt darunter; das oberste liegt innen.
        guard let best = fitting.map(\.quality).max() else { return nil }
        return fitting.filter { $0.quality > best - 0.1 }.min { $0.quad.area < $1.quad.area }?.quad
    }

    /// Schrift läuft entlang der Kanten ihres Blatts. Liegt ein Umriss schief dazu, stammen seine Kanten von einem Blatt darunter.
    /// Wenige Zeilen verraten die Richtung nicht sicher.
    private static func isAligned(_ quad: Quad, with text: (lines: PrintedLines, angle: CGFloat), width w: CGFloat, height h: CGFloat) -> Bool {
        guard text.lines.count >= 4 else { return true }
        let c = quad.corners.map { CGPoint(x: $0.x * w, y: $0.y * h) }
        // Je zwei gegenüberliegende Seiten zusammen gleichen die Perspektive aus.
        return (0..<2).contains { side in
            let next = side + 1, across = (side + 2) % 4, last = (side + 3) % 4
            let angle = atan2(c[next].y - c[side].y + c[across].y - c[last].y, c[next].x - c[side].x + c[across].x - c[last].x) - text.angle
            return abs(angle - (angle / (.pi / 2)).rounded() * .pi / 2) < 6 * .pi / 180
        }
    }

    /// Kein Blatt hat im Raum so schiefe Winkel oder so steile Absätze im Rand; dann stammen die Ecken oft von verschiedenen Blättern.
    static func isDoubtful(_ quad: Quad, in edges: EdgeBitmap) -> Bool {
        isDoubtful(quad, width: CGFloat(edges.width), height: CGFloat(edges.height))
    }

    static func isDoubtful(_ quad: Quad, width w: CGFloat, height h: CGFloat) -> Bool {
        let projection = Projection(quad.corners)
        if PageOutline.step(quad) > 0.04 || abs(projection.skew(width: w, height: h)) > 0.06 { return true }
        // Fast A4, aber etwas zu lang oder zu breit: Darunter kann der Rand eines zweiten Blatts hervorschauen.
        let steepness = projection.steepness(width: w, height: h), shape = abs(max(steepness, 1 / steepness) / 2.0.squareRoot() - 1)
        return shape > 0.03 && shape < 0.15
    }

    /// Abweichung von einem rechtwinkligen Blatt im A4-Verhältnis; kleine Fehler durch gewelltes Papier zählen nicht.
    static func misfit(_ corners: [CGPoint], _ edges: EdgeBitmap) -> CGFloat {
        let w = CGFloat(edges.width), h = CGFloat(edges.height), projection = Projection(corners), steepness = projection.steepness(width: w, height: h)
        let shape = abs(max(steepness, 1 / steepness) / 2.0.squareRoot() - 1)
        return 5 * max(abs(projection.skew(width: w, height: h)) - 0.02, 0) + 4 * max(shape - 0.03, 0)
    }

    private static func sheets(_ mask: PageMask, _ edges: EdgeBitmap) -> [Quad] {
        let w = CGFloat(edges.width), h = CGFloat(edges.height), corners = corners(of: mask, aspect: w / h).map { CGPoint(x: $0.x * w, y: $0.y * h) }, c = corners.count
        guard c >= 3 else { return [] }
        // Von jeder Ecke aus Strahlen in alle Richtungen: Wie durchgehend liegt eine Kante darunter? `ahead` läuft im Uhrzeigersinn um das Blatt.
        let steps = 720, unit = 2 * CGFloat.pi / CGFloat(steps), directions = (0..<steps).map { CGPoint(x: cos(CGFloat($0) * unit), y: sin(CGFloat($0) * unit)) }
        let rays = (corners.map { ($0, 1) } + corners.map { ($0, -1) }).parallelMap { p, outward in directions.map { edges.ray(from: p, $0, outward: outward) } }, ahead = Array(rays[..<c]), back = Array(rays[c...])
        func step(_ p: CGPoint, _ q: CGPoint) -> Int { (Int((atan2(q.y - p.y, q.x - p.x) / unit).rounded()) + steps) % steps }
        func share(_ ray: [Float], _ length: CGFloat) -> CGFloat {
            let k = Int(length / EdgeBitmap.rayStep)
            return k < 4 || k >= ray.count + 3 ? 0 : CGFloat(ray[min(k, ray.count - 1)]) / CGFloat(k)
        }
        let triples = (0..<c).flatMap { middle in (1..<c - 1).flatMap { before in (1..<c - before).map { (middle, before, $0) } } }
        let found = triples.parallelMap { middle, before, after -> (quad: Quad, score: CGFloat)? in
            let i = (middle + c - before) % c, j = (middle + after) % c, a = corners[i], b = corners[middle], d = corners[j]
            let first = hypot(a.x - b.x, a.y - b.y), second = hypot(d.x - b.x, d.y - b.y)
            guard min(first, second) > 0.2 * max(w, h) else { return nil }
            // Die vierte Ecke liegt gegenüber der mittleren, ungefähr wie in einem Parallelogramm.
            let guess = CGPoint(x: a.x + d.x - b.x, y: a.y + d.y - b.y), towardsA = step(a, guess), towardsD = step(d, guess)
            var best: (score: CGFloat, corner: CGPoint) = (0.6, .zero)
            for m in -64...64 { for n in -64...64 {
                let s = (towardsA + m + steps) % steps, t = (towardsD + n + steps) % steps, u = directions[s], v = directions[t], cross = u.x * v.y - u.y * v.x
                guard abs(cross) > 0.3 else { continue }
                let length = ((d.x - a.x) * v.y - (d.y - a.y) * v.x) / cross, e = CGPoint(x: a.x + length * u.x, y: a.y + length * u.y)
                guard length > 0, e.x >= 0, e.y >= 0, e.x <= w, e.y <= h else { continue }
                let one = share(back[i][s], length), two = share(ahead[j][t], hypot(e.x - d.x, e.y - d.y)), edge = min(one, two) + (one + two) / 2
                guard edge > 1.2, edge > best.score else { continue }
                let score = edge - misfit([a, b, d, e].map { CGPoint(x: $0.x / w, y: $0.y / h) }, edges)
                if score > best.score { best = (score, e) }
            } }
            guard best.corner != .zero else { return nil }
            let quad = CornerDetector.ordered([a, b, d, best.corner].map { CGPoint(x: $0.x / w, y: $0.y / h) })
            guard quad.isConvex, quad.area > 0.03 else { return nil }
            return (quad, best.score + (share(ahead[i][step(a, b)], first) + share(ahead[middle][step(b, d)], second)) / 2)
        }.compactMap { $0 }
        return found.sorted { $0.score > $1.score }.prefix(16).map(\.quad)
    }

    /// Legt das Viereck auf die Kanten und bewertet, wie deutlich und wie blattförmig es ist.
    private static func settled(_ quad: Quad, _ edges: EdgeBitmap) -> [(quad: Quad, quality: CGFloat)] {
        // Neben der schwachen Kante liegt oft Schrift; je nach Suchbreite trifft ein anderer Anlauf besser.
        [0.02, 0.012, 0.006].flatMap { reach -> [Quad] in
            guard let first = edges.fitted(quad, reach: reach)?.quad else { return [] }
            return [first, edges.fitted(first, reach: 0.006)?.quad].compactMap { $0 }
        }.map { quad in
            let sides = edges.clarity(quad)
            return (quad, sides.min()! + sides.reduce(0, +) / 4 - 2 * misfit(quad.corners, edges))
        }
    }

    /// Eine Ecke neben dem Papier gehört zu keinem Blatt.
    private static func best(_ fits: [(quad: Quad, quality: CGFloat)], _ mask: PageMask) -> (quad: Quad, quality: CGFloat)? {
        fits.map { fit in (fit.quad, fit.quality - 10 * max((fit.quad.corners.map { mask.distance(to: $0) }.max() ?? 0) - 0.008, 0)) }.max { $0.1 < $1.1 }
    }

    /// Alle nach außen zeigenden Ecken des Umrisses, auch die kleinen, mit denen ein Blatt nur knapp über das andere ragt.
    private static func corners(of mask: PageMask, aspect: CGFloat) -> [CGPoint] {
        let outline = mask.contour(), n = 900
        guard outline.count > 80 else { return [] }
        let rough = PageOutline.resampled(outline.map { CGPoint(x: $0.x * aspect, y: $0.y) }, count: n), points = PageOutline.smoothed(rough, radius: 2)
        func turn(_ i: Int, _ reach: Int) -> CGFloat {
            let a = points[(i - reach + n) % n], b = points[i], c = points[(i + reach) % n]
            let u = CGPoint(x: b.x - a.x, y: b.y - a.y), v = CGPoint(x: c.x - b.x, y: c.y - b.y)
            return atan2(u.x * v.y - u.y * v.x, u.x * v.x + u.y * v.y) / (.pi / 2)
        }
        let sharpness = (0..<n).map { max((turn($0, 5) + turn($0, 9)) / 2, (turn($0, 11) + turn($0, 22)) / 2) }
        let tips = (0..<n).filter { i in sharpness[i] > 0.3 && (-7...7).allSatisfy { sharpness[(i + $0 + n) % n] <= sharpness[i] } }
        return tips.sorted { sharpness[$0] > sharpness[$1] }.prefix(14).sorted().map { i in
            // Das Glätten rundet Ecken ab; der äußerste Punkt des ungeglätteten Umrisses liegt näher an der Spitze.
            let a = points[(i - 9 + n) % n], b = points[(i + 9) % n], out = CGPoint(x: 2 * points[i].x - a.x - b.x, y: 2 * points[i].y - a.y - b.y)
            let tip = (-5...5).map { rough[(i + $0 + n) % n] }.max { $0.x * out.x + $0.y * out.y < $1.x * out.x + $1.y * out.y }!
            return CGPoint(x: tip.x / aspect, y: tip.y)
        }
    }
}

extension EdgeBitmap {
    static let rayStep: CGFloat = 12

    /// Laufende Summe der Kantendeutlichkeit (0 bis 1 je Schritt) entlang eines Strahls. Schon wenige Helligkeitsstufen zählen,
    /// denn Weiß auf Weiß hebt sich kaum stärker ab; glattes Papier rauscht nur um eine Stufe.
    fileprivate func ray(from p: CGPoint, _ d: CGPoint, outward: CGFloat) -> [Float] {
        let n = CGPoint(x: d.y * outward, y: -d.x * outward), reach = 8
        var sums: [Float] = [0], lines = [Float](repeating: 0, count: 2 * reach + 9)
        for k in 1..<200 {
            let c = CGPoint(x: p.x + d.x * CGFloat(k) * Self.rayStep, y: p.y + d.y * CGFloat(k) * Self.rayStep)
            guard c.x > 0, c.y > 0, c.x < CGFloat(width), c.y < CGFloat(height) else { break }
            for i in lines.indices {
                let o = CGFloat(i - reach - 4)
                lines[i] = brightness(from: CGPoint(x: c.x - 12 * d.x + n.x * o, y: c.y - 12 * d.y + n.y * o), step: CGPoint(x: 3 * d.x, y: 3 * d.y), count: 9)
            }
            var best: Float = 0
            for i in 4..<lines.count - 4 { best = max(best, (lines[i - 4] + lines[i - 3] + lines[i - 2] - lines[i + 2] - lines[i + 3] - lines[i + 4]) / 81) }
            sums.append(sums.last! + (best < 2.5 ? 0 : min(best, 5) / 5))
        }
        return sums
    }

    /// Anteil jeder Seite, unter dem eine durchgehende Kante von hell nach dunkel liegt. Buchstaben sind nur stellenweise dunkel und fallen heraus.
    fileprivate func clarity(_ quad: Quad) -> [CGFloat] {
        let projection = Projection(quad.corners), w = CGFloat(width), h = CGFloat(height), stations = 30
        func steady(_ c: CGPoint, _ d: CGPoint) -> Float {
            var best: Float = 0
            // Je Stelle längs der Kante die Helligkeit quer dazu; alle Verschiebungen nutzen dieselben Werte.
            let across = (-4...4).map { k -> [Float] in
                let t = CGFloat(3 * k)
                return (-7...7).map { brightness(from: CGPoint(x: c.x + d.x * t + d.y * CGFloat($0), y: c.y + d.y * t - d.x * CGFloat($0)), step: .zero, count: 1) }
            }
            for o in 4...10 {
                let steps = across.map { v in (v[o - 4] + v[o - 3] + v[o - 2] - v[o + 2] - v[o + 3] - v[o + 4]) / 9 }.sorted()
                best = max(best, min(steps[2] * 2, steps[4]))
            }
            return best < 2 ? 0 : min(best, 4) / 4
        }
        return (0..<4).map { side in
            func at(_ t: CGFloat) -> CGPoint {
                let p = switch side { case 0: quad.map(t, 0, projection); case 1: quad.map(1, t, projection); case 2: quad.map(1 - t, 1, projection); default: quad.map(0, 1 - t, projection) }
                return CGPoint(x: p.x * w, y: p.y * h)
            }
            return (0..<stations).reduce(0) { sum, i in
                let t = 0.03 + 0.94 * CGFloat(i) / CGFloat(stations - 1), a = at(t - 0.02), b = at(t + 0.02), length = max(hypot(b.x - a.x, b.y - a.y), 0.01)
                return sum + CGFloat(steady(at(t), CGPoint(x: (b.x - a.x) / length, y: (b.y - a.y) / length))) / CGFloat(stations)
            }
        }
    }
}

private extension PageMask {
    /// Abstand eines Punkts von der Maske, höchstens etwa 0,06.
    func distance(to p: CGPoint) -> CGFloat {
        let n = Self.size, x = Int(p.x * CGFloat(n)), y = Int(p.y * CGFloat(n))
        var best = 900
        for dy in -30...30 { for dx in -30...30 where dx * dx + dy * dy < best {
            if inside[min(max(y + dy, 0), n - 1) * n + min(max(x + dx, 0), n - 1)] { best = dx * dx + dy * dy }
        } }
        return CGFloat(best).squareRoot() / CGFloat(n)
    }
}

extension Array {
    /// Verteilt unabhängige Rechnungen auf alle Prozessorkerne; die Reihenfolge bleibt.
    func parallelMap<T>(_ transform: (Element) -> T) -> [T] {
        withoutActuallyEscaping(transform) { transform in
            nonisolated(unsafe) let transform = transform, items = self
            return [T](unsafeUninitializedCapacity: count) { buffer, filled in
                nonisolated(unsafe) let start = buffer.baseAddress
                DispatchQueue.concurrentPerform(iterations: items.count) { i in (start! + i).initialize(to: transform(items[i])) }
                filled = items.count
            }
        }
    }
}
