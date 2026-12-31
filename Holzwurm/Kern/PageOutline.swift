import CoreGraphics
import Foundation

/// Umrissmaske eines Dokuments, wie Vision sie liefert. Daraus entstehen vier Ecken und gewölbte Seitenlinien.
struct PageMask {
    static let size = 512
    private(set) var inside: [Bool]
    private(set) var count = 0
    private var size: Int { Self.size }

    init?(_ quad: Quad) {
        let n = CGFloat(Self.size)
        guard let context = CGContext(data: nil, width: Self.size, height: Self.size, bitsPerComponent: 8, bytesPerRow: Self.size, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.addLines(between: quad.outline().map { CGPoint(x: $0.x * n, y: (1 - $0.y) * n) })
        context.closePath(); context.fillPath()
        guard let image = context.makeImage() else { return nil }
        self.init(image)
    }

    init?(_ image: CGImage) {
        let n = Self.size
        var pixels = [UInt8](repeating: 0, count: n * n)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return nil }
        inside = pixels.map { $0 > 127 }
        keepLargestPart()
        guard count > n * n / 120 else { return nil }
    }

    /// Nur die größte zusammenhängende Fläche zählt.
    private mutating func keepLargestPart() {
        let n = size
        var label = [Int32](repeating: 0, count: n * n), stack: [Int] = [], best: (id: Int32, count: Int) = (0, 0), id: Int32 = 0
        for start in 0..<n * n where inside[start] && label[start] == 0 {
            id += 1; label[start] = id; stack.append(start)
            var area = 0
            while let i = stack.popLast() {
                area += 1
                let x = i % n
                if x > 0, inside[i - 1], label[i - 1] == 0 { label[i - 1] = id; stack.append(i - 1) }
                if x < n - 1, inside[i + 1], label[i + 1] == 0 { label[i + 1] = id; stack.append(i + 1) }
                if i >= n, inside[i - n], label[i - n] == 0 { label[i - n] = id; stack.append(i - n) }
                if i < n * (n - 1), inside[i + n], label[i + n] == 0 { label[i + n] = id; stack.append(i + n) }
            }
            if area > best.count { best = (id, area) }
        }
        for i in inside.indices { inside[i] = best.count > 0 && label[i] == best.id }
        count = best.count
    }

    private init(inside: [Bool]) { self.inside = inside }

    func intersection(_ other: PageMask) -> PageMask? { PageMask(cleaned: zip(inside, other.inside).map { $0 && $1 }) }

    /// Entfernt dünne Anhängsel und behält die größte Fläche.
    init?(cleaned area: [Bool], radius: Int = 3) {
        self.init(inside: area)
        let n = size
        func spread(_ source: [Bool], _ value: Bool) -> [Bool] {
            // Zwei Durchgänge, waagerecht und senkrecht, mit Abstand zum letzten Treffer.
            var result = source
            for step in [1, n] {
                let input = result, outer = step == 1 ? n : 1
                for line in 0..<n {
                    var last = -radius - 1
                    for i in 0..<n { let k = line * outer + i * step; if input[k] == value { last = i }; if i - last <= radius { result[k] = value } }
                    last = n + radius + 1
                    for i in stride(from: n - 1, through: 0, by: -1) { let k = line * outer + i * step; if input[k] == value { last = i }; if last - i <= radius { result[k] = value } }
                }
            }
            return result
        }
        let core = PageMask(inside: spread(inside, false)).largest
        let grown = spread(core.inside, true)
        inside = zip(grown, area).map { $0 && $1 }
        keepLargestPart()
        guard count > n * n / 120 else { return nil }
    }

    private var largest: PageMask { var copy = self; copy.keepLargestPart(); return copy }

    /// Gemeinsame Fläche im Verhältnis zur Gesamtfläche.
    func overlap(_ other: PageMask) -> CGFloat {
        var both = 0
        for i in inside.indices where inside[i] && other.inside[i] { both += 1 }
        return CGFloat(both) / CGFloat(max(count + other.count - both, 1))
    }

    /// Äußerer Rand im Uhrzeigersinn, Werte von 0 bis 1.
    func contour() -> [CGPoint] {
        let n = size
        guard let first = inside.firstIndex(of: true) else { return [] }
        func has(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < n && y < n && inside[y * n + x] }
        // Läuft auf den Pixelkanten, das Papier liegt rechts.
        let steps = [(1, 0), (0, 1), (-1, 0), (0, -1)]
        var x = first % n, y = first / n, heading = 0, points: [CGPoint] = []
        let start = (x, y)
        repeat {
            points.append(CGPoint(x: CGFloat(x) / CGFloat(n), y: CGFloat(y) / CGFloat(n)))
            x += steps[heading].0; y += steps[heading].1
            let left: Bool, right: Bool
            switch heading {
            case 0: left = has(x, y - 1); right = has(x, y)
            case 1: left = has(x, y); right = has(x - 1, y)
            case 2: left = has(x - 1, y); right = has(x - 1, y - 1)
            default: left = has(x - 1, y - 1); right = has(x, y - 1)
            }
            if left { heading = (heading + 3) % 4 } else if !right { heading = (heading + 1) % 4 }
        } while (x, y) != start && points.count < 8 * n
        return points
    }
}

enum PageOutline {
    static let samples = 33

    /// Vier Ecken auf dem Umriss und die Wölbung der Seiten dazwischen. `aspect`: Breite durch Höhe des Bildes.
    static func quad(from mask: PageMask, aspect: CGFloat) -> (quad: Quad, regularity: CGFloat)? {
        let raw = mask.contour()
        guard raw.count > 80 else { return nil }
        // Gleichmäßig verteilen und Treppenstufen glätten, in Einheiten der Bildhöhe.
        let points = unfolded(smoothed(resampled(raw.map { CGPoint(x: $0.x * aspect, y: $0.y) }, count: 400), radius: 2))
        guard let corners = corners(of: points) else { return nil }
        var ordered = corners
        // Erste Ecke ist die, die im Bild am weitesten oben links liegt.
        let image = corners.map { CGPoint(x: points[$0].x / aspect, y: points[$0].y) }
        let start = image.indices.min { image[$0].x + image[$0].y < image[$1].x + image[$1].y }!
        ordered = Array(corners[start...] + corners[..<start])
        var quad = Quad(corners: ordered.map { CGPoint(x: points[$0].x / aspect, y: points[$0].y) })
        guard quad.isConvex else { return nil }
        let sides = (0..<4).map { side -> [CGPoint] in
            let from = ordered[side], to = ordered[(side + 1) % 4]
            return (0...((to - from + points.count) % points.count)).map { let p = points[(from + $0) % points.count]; return CGPoint(x: p.x / aspect, y: p.y) }
        }
        quad.bends = bends(for: quad, sides: sides)
        // Ein Blatt füllt sein Viereck gut aus und hat einen kurzen Rand; Kabel, Finger und Nachbarn verlängern ihn.
        func length(_ p: [CGPoint]) -> CGFloat { p.indices.reduce(0) { $0 + hypot(p[$1].x - p[($1 + 1) % p.count].x, p[$1].y - p[($1 + 1) % p.count].y) } }
        let rim = length(ordered.map { points[$0] }) / length(points)
        let filled = CGFloat(mask.count) / CGFloat(PageMask.size * PageMask.size), share = min(filled, quad.area) / max(filled, quad.area)
        return (quad, min(rim, 1) * share)
    }

    /// Abstände der Seitenpunkte von der geraden Seite, gemessen in der entzerrten Seite.
    static func bends(for quad: Quad, sides: [[CGPoint]]) -> [[CGFloat]] {
        let projection = Projection(quad.corners)
        return (0..<4).map { side in
            let points = sides[side].map { projection.page($0) }.map { p -> (t: CGFloat, d: CGFloat) in
                switch side { case 0: (p.x, -p.y); case 1: (p.y, p.x - 1); case 2: (1 - p.x, p.y - 1); default: (1 - p.y, -p.x) }
            }
            var values = [CGFloat](repeating: 0, count: samples), index = 0
            // Bei Überhängen zählt der erste Durchgang.
            var rising: [(t: CGFloat, d: CGFloat)] = []
            for point in points where point.t > (rising.last?.t ?? -1) { rising.append(point) }
            guard rising.count > 1 else { return values }
            for i in 1..<samples - 1 {
                let t = CGFloat(i) / CGFloat(samples - 1)
                while index < rising.count - 2, rising[index + 1].t < t { index += 1 }
                let a = rising[index], b = rising[index + 1], share = min(max((t - a.t) / max(b.t - a.t, 0.0001), 0), 1)
                values[i] = min(max(a.d + (b.d - a.d) * share, -0.45), 0.45)
            }
            return values
        }
    }

    /// Steilster Absatz im Verlauf der Seiten. Papier wölbt sich allmählich; Schatten und Finger schneiden Stufen.
    static func step(_ quad: Quad) -> CGFloat {
        (quad.bends ?? []).reduce(0) { most, side in (3..<side.count - 3).reduce(most) { max($0, abs(side[$1 + 1] - side[$1 - 1])) } }
    }

    /// So stark gewölbt und zugleich gestuft ist kein Blatt: Das ist der Umriss mehrerer Blätter, und Geradebiegen würde die Schrift
    /// verzerren. Dann lieber das kleinste Rechteck darum, mit etwas mehr Rand.
    static func withoutDistortion(_ quad: Quad, aspect: CGFloat) -> Quad {
        guard step(quad) > 0.06, (quad.bends ?? []).joined().contains(where: { abs($0) > 0.1 }) else { return quad }
        let points = quad.outline().map { CGPoint(x: $0.x * aspect, y: $0.y) }
        let boxes = (0..<90).map { degree -> (area: CGFloat, corners: [CGPoint]) in
            let angle = CGFloat(degree) * .pi / 180, u = CGPoint(x: cos(angle), y: sin(angle)), v = CGPoint(x: -u.y, y: u.x)
            let along = points.map { $0.x * u.x + $0.y * u.y }, across = points.map { $0.x * v.x + $0.y * v.y }
            let a = along.min()!, b = along.max()!, c = across.min()!, d = across.max()!
            return ((b - a) * (d - c), [(a, c), (b, c), (b, d), (a, d)].map { CGPoint(x: ($0.0 * u.x + $0.1 * v.x) / aspect, y: $0.0 * u.y + $0.1 * v.y) })
        }
        // Außerhalb des Fotos gibt es nichts zu zeigen; gerade zum Bildrand passt immer ein Rechteck.
        let fitting = boxes.dropFirst().filter { $0.corners.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) } } + boxes.prefix(1)
        return CornerDetector.ordered(fitting.min { $0.area < $1.area }!.corners.map { CGPoint(x: min(max($0.x, 0), 1), y: min(max($0.y, 0), 1)) })
    }

    /// Papier wölbt sich in ruhigen Bögen, ein gefalteter Brief wechselt höchstens zweimal die Richtung. Schlängelt sich eine Seite öfter,
    /// ohne dass die gegenüberliegende das auch tut, folgt sie etwa dem Aufdruck eines hellen Blatts darunter und würde die Schrift
    /// verbiegen; sie gilt dann als gerade.
    static func withoutFalseWaves(_ quad: Quad) -> Quad {
        guard let bends = quad.bends, bends.count == 4 else { return quad }
        let turns = bends.map(turningPoints)
        return (0..<4).reduce(quad) { turns[$1] >= 3 && turns[($1 + 2) % 4] < 2 ? straightened($0, side: $1) : $0 }
    }

    /// Ersetzt eine geschlängelte Seite durch eine Gerade. Die Einbuchtungen liegen auf der Papierkante, die Ausbuchtungen auf dem Blatt
    /// darunter: Berührt eine Gerade von einer der Ecken aus die Einbuchtungen, rückt die andere Ecke auf sie.
    private static func straightened(_ quad: Quad, side: Int) -> Quad {
        guard let bends = quad.bends else { return quad }
        let values = bends[side], last = values.count - 1
        var flat = quad
        flat.bends?[side] = [CGFloat](repeating: 0, count: values.count)
        /// Wie weit die Ecke gegenüber dem Drehpunkt nach innen rückt und wie viel dabei höchstens abgeschnitten würde.
        func depth(movesStart: Bool) -> (inset: CGFloat, gap: CGFloat) {
            func share(_ i: Int) -> CGFloat { let t = CGFloat(i) / CGFloat(last); return movesStart ? 1 - t : t }
            let inset = values.indices.filter { share($0) > 0.15 }.map { -values[$0] / share($0) }.max() ?? 0
            return (inset, values.indices.reduce(0) { $0 + values[$1] + inset * share($1) } / CGFloat(values.count))
        }
        let start = depth(movesStart: true), end = depth(movesStart: false), movesStart = start.gap <= end.gap, inset = movesStart ? start.inset : end.inset
        guard inset > 0.004, inset < 0.05 else { return flat }

        let projection = Projection(quad.corners), corner = movesStart ? side : (side + 1) % 4, neighbour = movesStart ? (side + 3) % 4 : (side + 1) % 4
        var sides = (0..<4).map { index in (0...last).map { i -> CGPoint in
            let t = CGFloat(i) / CGFloat(last)
            return switch index { case 0: flat.map(t, 0, projection); case 1: flat.map(1, t, projection); case 2: flat.map(1 - t, 1, projection); default: flat.map(0, 1 - t, projection) }
        } }
        // Die Ecke gleitet auf der Nachbarseite nach innen.
        let t = movesStart ? 1 - inset : inset, position = t * CGFloat(last), k = min(Int(position), last - 1), a = sides[neighbour][k], b = sides[neighbour][k + 1], f = position - CGFloat(k)
        let moved = CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
        var result = Quad(corners: quad.corners)
        result.corners[corner] = moved
        guard result.isConvex else { return flat }
        sides[side] = [result.corners[side], result.corners[(side + 1) % 4]]
        sides[neighbour] = movesStart ? Array(sides[neighbour][...k]) + [moved] : [moved] + Array(sides[neighbour][(k + 1)...])
        result.bends = self.bends(for: result, sides: sides)
        return result
    }

    /// Wie oft eine Seite deutlich die Richtung wechselt. Kleines Zittern unter 0,6 Prozent der Seitenlänge zählt nicht.
    static func turningPoints(_ side: [CGFloat]) -> Int {
        guard var low = side.first else { return 0 }
        var high = low, heading = 0, count = 0
        for value in side {
            if heading >= 0, high - value > 0.006 { if heading > 0 { count += 1 }; heading = -1; low = value } else if heading <= 0, value - low > 0.006 { if heading < 0 { count += 1 }; heading = 1; high = value }
            low = min(low, value); high = max(high, value)
        }
        return count
    }

    // MARK: Ecken

    /// Eine umgeknickte Ecke schneidet den Umriss gerade ab. Die Seiten werden bis zu ihrem Schnittpunkt verlängert.
    private static func unfolded(_ points: [CGPoint]) -> [CGPoint] {
        let n = points.count
        func at(_ i: Int) -> CGPoint { points[(i % n + n) % n] }
        func angle(_ i: Int, _ j: Int) -> CGFloat { atan2(at(j).y - at(i).y, at(j).x - at(i).x) }
        func turn(_ a: CGFloat, _ b: CGFloat) -> CGFloat { let d = (b - a) * 180 / .pi; return d - 360 * (d / 360).rounded() }
        /// Größte Abweichung von der geraden Verbindung, in Punktabständen.
        let spacing = max(points.indices.reduce(0) { $0 + hypot(at($1 + 1).x - points[$1].x, at($1 + 1).y - points[$1].y) } / CGFloat(n), 0.00001)
        func bow(_ i: Int, _ j: Int) -> CGFloat {
            let a = at(i), b = at(j), length = max(hypot(b.x - a.x, b.y - a.y), 0.00001)
            return (i...j).map { abs((b.x - a.x) * (at($0).y - a.y) - (b.y - a.y) * (at($0).x - a.x)) / length }.max()! / spacing
        }
        var folds: [(from: Int, to: Int, corner: CGPoint, quality: CGFloat)] = []
        for from in 0..<n { for length in 6...42 {
            let to = from + length, before = angle(from - 14, from - 2), middle = angle(from + 1, to - 1), after = angle(to + 2, to + 14)
            let first = turn(before, middle), second = turn(middle, after)
            guard first > 22, second > 22, first < 72, second < 72, abs(first + second - 90) < 24 else { continue }
            let uneven = max(bow(from + 1, to - 1), bow(from - 14, from - 2), bow(to + 2, to + 14))
            guard uneven < 0.45 else { continue }
            let a = at(from - 2), b = at(to + 2), r = CGPoint(x: cos(before), y: sin(before)), s = CGPoint(x: cos(after), y: sin(after)), cross = r.x * s.y - r.y * s.x
            guard abs(cross) > 0.3 else { continue }
            let t = ((b.x - a.x) * s.y - (b.y - a.y) * s.x) / cross
            guard t > 0 else { continue }
            folds.append((from, to, CGPoint(x: a.x + t * r.x, y: a.y + t * r.y), CGFloat(length) - 20 * uneven))
        } }
        guard !folds.isEmpty else { return points }
        var result = points, used: [Range<Int>] = []
        for fold in folds.sorted(by: { $0.quality > $1.quality }) where !used.contains(where: { r in [0, n, -n].contains { r.overlaps(fold.from - 4 + $0..<fold.to + 4 + $0) } }) {
            used.append(fold.from - 4..<fold.to + 4)
            // Gleich viele Punkte wie zuvor, nur über die echte Ecke geführt.
            let a = at(fold.from - 1), b = at(fold.to + 1), half = (fold.to - fold.from) / 2
            for k in fold.from...fold.to {
                let i = k - fold.from, first = i <= half, share = first ? CGFloat(i + 1) / CGFloat(half + 1) : CGFloat(i - half) / CGFloat(fold.to - fold.from - half + 1)
                let p = first ? a : fold.corner, q = first ? fold.corner : b
                result[(k % n + n) % n] = CGPoint(x: p.x + (q.x - p.x) * share, y: p.y + (q.y - p.y) * share)
            }
        }
        return result
    }


    private static func corners(of points: [CGPoint]) -> [Int]? {
        let n = points.count
        // Wie stark knickt der Umriss an jeder Stelle nach innen ab? 1 entspricht einem rechten Winkel.
        func turn(_ i: Int, _ reach: Int) -> CGFloat {
            let a = points[(i - reach + n) % n], b = points[i], c = points[(i + reach) % n]
            let u = CGPoint(x: b.x - a.x, y: b.y - a.y), v = CGPoint(x: c.x - b.x, y: c.y - b.y)
            return atan2(u.x * v.y - u.y * v.x, u.x * v.x + u.y * v.y) / (.pi / 2)
        }
        let sharpness = (0..<n).map { i in min(max((turn(i, 6) + turn(i, 14)) / 2, 0), 1.15) }
        let center = CGPoint(x: points.reduce(0) { $0 + $1.x } / CGFloat(n), y: points.reduce(0) { $0 + $1.y } / CGFloat(n))
        func distance(_ i: Int) -> CGFloat { hypot(points[i].x - center.x, points[i].y - center.y) }
        var candidates = (0..<n).filter { i in
            sharpness[i] > 0.25 && (-5...5).allSatisfy { sharpness[(i + $0 + n) % n] <= sharpness[i] } || (-12...12).allSatisfy { distance((i + $0 + n) % n) <= distance(i) }
        }.sorted { sharpness[$0] > sharpness[$1] }
        candidates = Array(candidates.prefix(26)).sorted()
        for i in stride(from: 0, to: n, by: n / 8) where candidates.count < 12 { candidates.append(i) }
        candidates.sort()
        guard candidates.count >= 4 else { return nil }
        func cross(_ a: CGPoint, _ b: CGPoint) -> CGFloat { a.x * b.y - a.y * b.x }
        let total = abs((0..<n).reduce(CGFloat(0)) { $0 + cross(points[$1], points[($1 + 1) % n]) }) / 2
        guard total > 0 else { return nil }
        var best: (score: CGFloat, corners: [Int]) = (-1, [])
        let c = candidates.count
        for i in 0..<c { for j in i + 1..<c { for k in j + 1..<c { for l in k + 1..<c {
            let q = [candidates[i], candidates[j], candidates[k], candidates[l]], p = q.map { points[$0] }
            let area = abs(cross(p[0], p[1]) + cross(p[1], p[2]) + cross(p[2], p[3]) + cross(p[3], p[0])) / 2 / total
            guard area > 0.5 else { continue }
            let score = min(area, 1.08) + 0.16 * q.reduce(0) { $0 + min(sharpness[$1], 1) }
            if score > best.score { best = (score, q) }
        } } } }
        return best.score > 0 ? best.corners : nil
    }

    static func resampled(_ points: [CGPoint], count: Int) -> [CGPoint] {
        var lengths: [CGFloat] = [0]
        for i in points.indices { let a = points[i], b = points[(i + 1) % points.count]; lengths.append(lengths[i] + hypot(b.x - a.x, b.y - a.y)) }
        var index = 0
        return (0..<count).map { step in
            let target = lengths.last! * CGFloat(step) / CGFloat(count)
            while index < points.count - 1, lengths[index + 1] < target { index += 1 }
            let a = points[index], b = points[(index + 1) % points.count], share = (target - lengths[index]) / max(lengths[index + 1] - lengths[index], 0.000001)
            return CGPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
        }
    }

    static func smoothed(_ points: [CGPoint], radius: Int) -> [CGPoint] {
        let n = points.count, share = 1 / CGFloat(2 * radius + 1)
        return points.indices.map { i in
            (-radius...radius).reduce(CGPoint.zero) { let p = points[(i + $1 + n) % n]; return CGPoint(x: $0.x + p.x * share, y: $0.y + p.y * share) }
        }
    }
}
