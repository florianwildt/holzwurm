import CoreGraphics
import Foundation
import simd

/// Verschiebungen in beide Richtungen: `rows` richtet Zeilen aus, `columns` senkrechte Linien und Spalten.
struct PageField: Sendable {
    private var rows: [LineField] = [], columns: [LineField] = [], rowsFine: [LineField] = [], sideways = false

    func source(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
        sideways ? { CGPoint(x: $0.y, y: $0.x) }(upright(v, u)) : upright(u, v)
    }

    private func upright(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
        // Rückwärts durch die Schritte: Der letzte wurde auf die schon korrigierte Seite angewandt.
        var p = CGPoint(x: u, y: v)
        for field in rowsFine.reversed() { p.y += field.offset(p.x, p.y) }
        for field in columns.reversed() { p.x += field.offset(p.y, p.x) }
        for field in rows.reversed() { p.y += field.offset(p.x, p.y) }
        return p
    }

    init?(_ page: CGImage) {
        guard let coarse = Self.gray(page, width: 720) else { return nil }
        // Quer fotografierte Seiten werden wie aufrechte behandelt: Zeilen laufen in der Richtung, in der die Schrift dichter steht.
        let turned = coarse.turned
        func clarity(_ view: Gray, _ flipped: Bool) -> Float { LineField.clarity(view.bytes, width: view.width, height: view.height, flipped: flipped) }
        sideways = LineField.stroke(turned.bytes, width: turned.width, height: turned.height) > LineField.stroke(coarse.bytes, width: coarse.width, height: coarse.height)
        let start = sideways ? Self.gray(page, height: 720)?.turned : coarse
        guard let original = start else { return nil }
        var current = original
        var flipped = clarity(original, true) > clarity(original, false)
        for detail in [LineField.Detail.coarse, .bend] {
            guard let field = LineField(current.bytes, width: current.width, height: current.height, similarity: 0.5, flipped: flipped, detail) else { continue }
            rows.append(field)
            current = shifted(original)
            flipped = clarity(current, true) > clarity(current, false)
        }
        for _ in 0..<2 {
            let turned = current.turned
            guard let field = LineField(turned.bytes, width: turned.width, height: turned.height, similarity: 0.72, flipped: false, .column) else { break }
            columns.append(field)
            current = shifted(original)
        }
        // Letzte Runde in doppelter Auflösung: Zeilen und Tabellenlinien sollen auf den Punkt gerade laufen.
        if min(page.width, page.height) > 500, let sharp = sideways ? Self.gray(page, height: 1440)?.turned : Self.gray(page, width: 1440) {
            for _ in 0..<2 {
                let view = shifted(sharp)
                guard let field = LineField(view.bytes, width: view.width, height: view.height, similarity: 0.5, flipped: flipped, .fine) else { break }
                rowsFine.append(field)
            }
        }
        if rows.isEmpty, columns.isEmpty, rowsFine.isEmpty { return nil }
    }

    private struct Gray {
        let bytes: [UInt8], width: Int, height: Int
        /// An der Diagonale gespiegelt: Spalten werden Zeilen.
        var turned: Gray {
            var result = [UInt8](repeating: 0, count: width * height)
            for y in 0..<height { for x in 0..<width { result[x * height + y] = bytes[y * width + x] } }
            return Gray(bytes: result, width: height, height: width)
        }
    }

    private static func gray(_ page: CGImage, width: Int? = nil, height: Int? = nil) -> Gray? {
        func other(_ side: Int, _ a: Int, _ b: Int) -> Int { min(max(Int((CGFloat(side) * CGFloat(b) / CGFloat(a)).rounded()), side * 5 / 18), side * 7) }
        let w = width ?? other(height ?? 720, page.height, page.width), h = height ?? other(w, page.width, page.height)
        guard let small = ImageTools.resized(page, width: w, height: h, gray: true), let data = small.dataProvider?.data, let source = CFDataGetBytePtr(data) else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { bytes[y * w + x] = source[y * small.bytesPerRow + x] } }
        // Helle Schrift auf dunklem Grund wird umgekehrt gelesen.
        if bytes.reduce(0, { $0 + Int($1) }) < w * h * 100 { for i in bytes.indices { bytes[i] = 255 - bytes[i] } }
        return Gray(bytes: bytes, width: w, height: h)
    }

    private func shifted(_ image: Gray) -> Gray {
        let width = image.width, height = image.height, cell = 12, columns = width / cell + 2, rows = height / cell + 2
        var nodes: [SIMD2<Float>] = []
        nodes.reserveCapacity(rows * columns)
        for r in 0..<rows { for c in 0..<columns {
            let p = upright(CGFloat(c * cell) / CGFloat(width), CGFloat(r * cell) / CGFloat(height))
            nodes.append(SIMD2(Float(p.x) * Float(width), Float(p.y) * Float(height)))
        } }
        let limit = SIMD2(Float(width) - 1.01, Float(height) - 1.01), source = image.bytes, grid = nodes
        let bytes = [UInt8](unsafeUninitializedCapacity: width * height) { buffer, count in
            nonisolated(unsafe) let target = buffer.baseAddress!
            DispatchQueue.concurrentPerform(iterations: rows) { r in
                for y in min(r * cell, height)..<min((r + 1) * cell, height) {
                    let fy = Float(y - r * cell) / Float(cell)
                    for x in 0..<width {
                        let i = r * columns + x / cell, fx = Float(x % cell) / Float(cell)
                        let low = i + columns < grid.count ? i + columns : i
                        let top = grid[i] + (grid[i + 1] - grid[i]) * fx, bottom = grid[low] + (grid[low + 1] - grid[low]) * fx
                        let p = simd_clamp(top + (bottom - top) * fy, SIMD2(0, 0), limit), ix = Int(p.x), iy = Int(p.y), k = iy * width + ix
                        let ax = p.x - Float(ix), ay = p.y - Float(iy)
                        let upper = Float(source[k]) * (1 - ax) + Float(source[k + 1]) * ax, lower = Float(source[k + width]) * (1 - ax) + Float(source[k + width + 1]) * ax
                        target[y * width + x] = UInt8(upper * (1 - ay) + lower * ay + 0.5)
                    }
                }
            }
            count = width * height
        }
        return Gray(bytes: bytes, width: width, height: height)
    }
}

/// Restliche Wellen im Inneren einer Seite. Zeilen und Linien verraten sie: Streifen werden so gegeneinander verschoben, dass die
/// Schrift waagerecht durchläuft. Verglichen werden auch weit entfernte Streifen, damit Beträge neben einer leeren Fläche zu ihrer
/// Zeile passen. Das Ergebnis ist eine glatte Fläche: Papier wölbt sich in Bögen, einzelne Buchstaben dürfen nicht kippen.
struct LineField: Sendable {
    /// Stützwerte quer und längs, dazu die Weiten der Vergleiche. `coarse` findet die Bögen, `bend` folgt einzelnen Falten, `fine` holt die letzten Punkte.
    struct Detail: Sendable {
        let across: Int, down: Int, strips: Int, spacing: Int, radius: Int, smooth: Float
        let reaches: [(step: Int, window: Int, reach: Int)], rounds: [(steps: Int, tolerance: Float)]
        // Nahe Streifen mit kleinem Fenster, ferne mit großem: Nur so bleiben gleichmäßige Tabellenzeilen unterscheidbar.
        static let coarse = Detail(across: 11, down: 14, strips: 30, spacing: 12, radius: 14, smooth: 0.0012, reaches: [(1, 26, 7), (2, 30, 8), (4, 40, 10), (7, 60, 12), (12, 90, 12), (18, 90, 12), (24, 90, 12)],
                                   rounds: [(2, 4), (3, 6), (7, 6), (7, 3), (7, 2), (7, 1.5)])
        static let bend = Detail(across: 19, down: 26, strips: 30, spacing: 12, radius: 14, smooth: 0.00015, reaches: [(1, 26, 7), (2, 30, 8), (4, 40, 10), (7, 60, 12), (12, 90, 12), (18, 90, 12), (24, 90, 12)],
                                   rounds: [(2, 4), (3, 6), (7, 6), (7, 3), (7, 2), (7, 1.5)])
        /// Für Spalten: nur weite Bögen. Eingerückte Zeilen, etwa „10.“ unter „9.“, sind gewollt und dürfen die Schrift nicht schräg stellen.
        static let column = Detail(across: 5, down: 7, strips: 30, spacing: 12, radius: 14, smooth: 0.004, reaches: coarse.reaches, rounds: coarse.rounds)
        static let fine = Detail(across: 35, down: 40, strips: 60, spacing: 12, radius: 20, smooth: 0.00001, reaches: [(1, 22, 11), (2, 22, 11), (3, 22, 11), (5, 22, 11), (8, 24, 8), (13, 26, 6), (20, 30, 6), (30, 30, 6)],
                                 rounds: [(8, 4), (8, 2), (8, 1), (8, 0.7)])
    }
    private var across = 0, down = 0
    /// Senkrechte Verschiebung als Anteil der Seitenhöhe, Stützwerte einer glatten Fläche.
    private var values: [Float] = []

    func offset(_ u: CGFloat, _ v: CGFloat) -> CGFloat {
        guard !values.isEmpty else { return 0 }
        let (i, a) = Self.spline(Float(u), across), (j, b) = Self.spline(Float(v), down)
        var sum: Float = 0
        for y in 0..<4 { for x in 0..<4 { sum += values[(j + y) * across + i + x] * a[x] * b[y] } }
        return CGFloat(sum)
    }

    /// Kubischer B-Spline: erster beteiligter Stützwert und die vier Gewichte.
    private static func spline(_ position: Float, _ count: Int) -> (Int, SIMD4<Float>) {
        let x = min(max(position, 0), 1) * Float(count - 3), i = min(Int(x), count - 4), t = x - Float(i), r = 1 - t
        return (i, SIMD4(r * r * r, 3 * t * t * t - 6 * t * t + 4, 3 * r * r * r - 6 * r * r + 4, t * t * t) / 6)
    }

    /// `sure`: an einer durchgehenden Linie gemessen, zählt immer voll.
    private struct Match { let left: Float, right: Float, row: Float, shift: Float, trust: Float, sure: Bool }

    /// Eine gedruckte Linie; der erste Vergleich verbindet ihre Enden.
    private struct Rule { let matches: [Match], isBent: Bool }

    /// Nil, wenn die Zeilen schon gerade sind oder zu wenig Schrift da ist. `bytes`: Grauwerte der bereits am Umriss geglätteten Seite.
    init?(_ bytes: [UInt8], width: Int, height: Int, similarity: Float, flipped: Bool, _ detail: Detail = .coarse) {
        let strips = max(min(detail.strips, width / 8), 8)
        guard height > 120, width > 200 else { return nil }
        let ruled = Self.rules(bytes, width: width, height: height, strips: strips)
        // Ohne die Linien selbst: Ob sie waagerecht gehören, entscheidet die Schrift ringsum.
        var ink = Self.ink(bytes, width: width, height: height, radius: detail.radius * 7 / 10)
        for line in ruled { for piece in line.matches.dropFirst() where piece.right - piece.left < 2.5 / Float(strips) {
            let from = Int(piece.left * Float(width)) - width / strips / 2 - 1, to = Int(piece.right * Float(width)) + width / strips / 2 + 1, thick = max(height / 340, 2) + 1
            for x in max(from, 0)..<min(to, width) {
                let y = Int(piece.row * Float(height) + piece.shift * ((Float(x) / Float(width) - piece.left) / (piece.right - piece.left) - 0.5))
                for row in max(y - thick, 0)...min(y + thick, height - 1) { ink[row * width + x] = 255 }
            }
        } }
        let profiles = Self.profiles(ink, width: width, height: height, strips: strips, radius: detail.radius, flipped: flipped)
        let spacing = detail.spacing, nodes = height / spacing + 1, reaches = detail.reaches
        let jobs = reaches.flatMap { r in (0..<max(strips - r.step, 0)).map { (k: $0, r: r) } }
        nonisolated(unsafe) var found = [[Match]](repeating: [], count: jobs.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: jobs.count) { [profiles, lock] n in
            let (k, r) = jobs[n], matches = Self.matches(profiles[k], profiles[k + r.step], spacing: spacing, window: r.window, reach: r.reach, similarity: r.step == 1 ? similarity : max(similarity, 0.6))
            let left = (Float(k) + 0.5) / Float(strips), right = (Float(k + r.step) + 0.5) / Float(strips)
            let result = matches.map { Match(left: left, right: right, row: Float($0.row) / Float(height), shift: $0.shift, trust: $0.trust * (r.step == 1 ? 1 : 0.6), sure: false) }
            lock.withLock { found[n] = result }
        }
        let near = found[0..<strips - 1].reduce(0) { $0 + $1.count }
        guard near * 12 > (strips - 1) * nodes || !ruled.isEmpty else { return nil }
        // Erst die sicheren Nachbarn, dann die fernen, soweit sie dazu passen.
        var field = [Float](repeating: 0, count: detail.across * detail.down)
        for (n, (steps, tolerance)) in detail.rounds.enumerated() {
            // Gerade Linien, die deutlich schräg zur Schrift laufen, sind so gezeichnet, etwa in Diagrammen. Sie bleiben schräg.
            // Gebogene liegen auf gewelltem Papier.
            let level = n < 2 && detail.radius <= 14 ? [] : ruled.filter { line in
                let ends = line.matches[0]
                return abs(Self.value(field, ends, detail) - ends.shift) < (line.isBent ? 0.06 : 0.022) * (ends.right - ends.left) * Float(width)
            }
            let used = zip(jobs, found).filter { $0.0.r.step <= reaches[steps - 1].step }.flatMap(\.1) + level.flatMap { $0.matches.dropFirst() }
            if used.isEmpty { continue }
            guard let next = Self.solve(used, from: field, tolerance: tolerance, detail) else { return nil }
            field = next
        }
        let limit = Float(width) * 0.05
        guard let largest = field.map(abs).max(), largest > (detail.radius > 14 ? 0.3 : 0.7), largest.isFinite else { return nil }
        across = detail.across; down = detail.down
        values = field.map { min(max($0, -limit), limit) / Float(height) }
    }

    /// Verschiebung zwischen den beiden Stellen eines Vergleichs nach der Fläche `field`.
    private static func value(_ field: [Float], _ match: Match, _ detail: Detail) -> Float {
        let (l, a) = spline(match.left, detail.across), (r, b) = spline(match.right, detail.across), (j, c) = spline(match.row, detail.down)
        var sum: Float = 0
        for y in 0..<4 { let row = (j + y) * detail.across; for x in 0..<4 { sum += (field[row + r + x] * b[x] - field[row + l + x] * a[x]) * c[y] } }
        return sum
    }

    /// Nur schmale dunkle Stellen, also Schrift und Linien, vor Weiß. Schatten und Falten verschwinden.
    private static func ink(_ bytes: [UInt8], width: Int, height: Int, radius: Int) -> [UInt8] {
        var paper = bytes
        for brighter in [true, false] {
            var left = radius, step = 1
            while left > 0 {
                let r = min(step, left)
                left -= r; step *= 2
                var across = paper
                paper.withUnsafeBufferPointer { from in across.withUnsafeMutableBufferPointer { to in
                    for y in 0..<height {
                        let row = y * width
                        if brighter { for x in r..<width - r { to[row + x] = max(from[row + x], max(from[row + x - r], from[row + x + r])) } }
                        else { for x in r..<width - r { to[row + x] = min(from[row + x], min(from[row + x - r], from[row + x + r])) } }
                    }
                } }
                across.withUnsafeBufferPointer { from in paper.withUnsafeMutableBufferPointer { to in
                    for y in 0..<height {
                        let row = y * width, up = max(y - r, 0) * width, low = min(y + r, height - 1) * width
                        if brighter { for x in 0..<width { to[row + x] = max(from[row + x], max(from[up + x], from[low + x])) } }
                        else { for x in 0..<width { to[row + x] = min(from[row + x], min(from[up + x], from[low + x])) } }
                    }
                } }
            }
        }
        return zip(bytes, paper).map { value, paper in
            let dark = 1 - Float(value) / Float(max(paper, 1))
            return UInt8(255 - 255 * min(max(dark - 0.06, 0), 1))
        }
    }

    /// Unterkanten der Schrift je Streifen und Zeile. Auf der Grundlinie stehen alle Zeichen, oben enden Ziffern, große und kleine
    /// Buchstaben verschieden hoch. Steht die Seite auf dem Kopf (`flipped`), liegt die Grundlinie oben.
    private static func profiles(_ bytes: [UInt8], width: Int, height: Int, strips: Int, radius: Int, flipped: Bool) -> [[Float]] {
        let stripWidth = width / strips
        return (0..<strips).map { k in
            let means = (0..<height).map { y in
                var sum = 0
                for x in k * stripWidth..<(k + 1) * stripWidth { sum += Int(bytes[y * width + x]) }
                return Float(sum) / Float(stripWidth)
            }
            return detail((0..<height).map { y in
                let slope = means[min(y + 1, height - 1)] - means[max(y - 1, 0)]
                return -max(flipped ? -slope : slope, 0)
            }, radius)
        }
    }

    /// Mittlere Länge der Schriftzüge in Zeilenrichtung, kleine Lücken überbrückt: Buchstaben stehen dicht, Zeilen mit Abstand.
    /// Lange Züge wie Tabellenlinien zählen begrenzt, sie laufen in beide Richtungen.
    static func stroke(_ bytes: [UInt8], width: Int, height: Int) -> Float {
        let ink = ink(bytes, width: width, height: height, radius: 10)
        var sum = 0, count = 0
        for y in 0..<height {
            var dark = 0, length = 0, gap = 0
            for x in 0...width {
                if x < width, ink[y * width + x] < 200 { dark += 1; length += gap + 1; gap = 0; continue }
                gap += 1
                if x == width || gap > 4, dark > 0 { sum += dark * min(length, 60); count += dark; dark = 0; length = 0 }
                if dark == 0 { gap = 0 }
            }
        }
        return Float(sum) / Float(max(count, 1))
    }

    /// Wie gut Streifen derselben Zeilen zueinander passen: an der Grundlinie am besten.
    static func clarity(_ bytes: [UInt8], width: Int, height: Int, flipped: Bool) -> Float {
        let strips = max(width / 24, 8), profiles = profiles(ink(bytes, width: width, height: height, radius: 10), width: width, height: height, strips: strips, radius: 14, flipped: flipped)
        var sum: Float = 0, places = 0
        for step in [1, 2, 3] { for k in 0..<strips - step {
            sum += matches(profiles[k], profiles[k + step], spacing: 12, window: 26, reach: 7, similarity: 0.5).reduce(0) { $0 + $1.score }
            places += height / 12 + 1
        } }
        return sum / Float(places)
    }

    /// Um wie viele Punkte liegt dieselbe Zeile im rechten Streifen tiefer?
    private static func matches(_ a: [Float], _ b: [Float], spacing: Int, window: Int, reach: Int, similarity: Float) -> [(row: Int, shift: Float, trust: Float, score: Float)] {
        let height = a.count
        return stride(from: 0, to: height, by: spacing).compactMap { center in
            let from = max(center - window, reach + 1), to = min(center + window, height - reach - 2)
            guard to - from > min(window, 40) else { return nil }
            var energy: Float = 0
            for y in from...to { energy += a[y] * a[y] }
            guard energy > Float(to - from) * 3 else { return nil }
            var scores = [Float](repeating: 0, count: 2 * reach + 1)
            for s in -reach...reach {
                var product: Float = 0, other: Float = 0
                for y in from...to { product += a[y] * b[y + s]; other += b[y + s] * b[y + s] }
                scores[s + reach] = other > Float(to - from) * 3 ? product / (energy * other).squareRoot() : 0
            }
            let best = scores.indices.max { scores[$0] < scores[$1] }!
            guard best > 0, best < 2 * reach, scores[best] > similarity else { return nil }
            let l = scores[best - 1], c = scores[best], r = scores[best + 1], bend = l - 2 * c + r
            return (center, Float(best - reach) + (bend < 0 ? 0.5 * (l - r) / bend : 0), min(-bend / (1.02 - c), 12) * (c - similarity + 0.05), c - similarity)
        }
    }

    /// Gedruckte Linien, etwa in Tabellen, von Streifen zu Streifen verfolgt. Sie überbrücken auch Stellen ohne Schrift.
    private static func rules(_ bytes: [UInt8], width: Int, height: Int, strips: Int) -> [Rule] {
        let stripWidth = width / strips, gap = max(height / 170, 4), edge = height * 15 / 1000 + gap
        guard height > 2 * edge + 10 else { return [] }
        // Höhen aller Linienstücke je Streifen: fast jede Spalte ist dort dunkler als knapp darüber und darunter.
        var pieces = [[Float]](repeating: [], count: strips)
        for k in 0..<strips {
            var share = [Int](repeating: 0, count: height), depth = [Int](repeating: 0, count: height)
            for y in edge..<height - edge {
                let row = y * width, up = row - gap * width, low = row + gap * width
                for x in k * stripWidth..<(k + 1) * stripWidth {
                    let contrast = min(Int(bytes[up + x]), Int(bytes[low + x])) - Int(bytes[row + x])
                    if contrast > 6 { share[y] += 1 }
                    depth[y] += max(contrast, 0)
                }
            }
            for y in edge..<height - edge where share[y] * 10 >= stripWidth * 8 && depth[y] >= depth[y - 1] && depth[y] > depth[y + 1] {
                var sum = 0, moment = 0
                for d in -2...2 { sum += depth[y + d]; moment += d * depth[y + d] }
                pieces[k].append(Float(y) + Float(moment) / Float(max(sum, 1)))
            }
        }
        var result: [Rule] = [], used = pieces.map { [Bool](repeating: false, count: $0.count) }
        for start in 0..<strips { for first in pieces[start].indices where !used[start][first] {
            var path = [(k: start, y: pieces[start][first])]
            var k = start + 1
            while k < strips, k - path.last!.k <= 2 {
                let last = path.last!, slope = path.count > 2 ? (last.y - path[path.count - 3].y) / Float(last.k - path[path.count - 3].k) : 0, expected = last.y + slope * Float(k - last.k)
                if let next = pieces[k].indices.filter({ !used[k][$0] }).min(by: { abs(pieces[k][$0] - expected) < abs(pieces[k][$1] - expected) }), abs(pieces[k][next] - expected) < Float(gap) * 0.6 {
                    used[k][next] = true
                    path.append((k, pieces[k][next]))
                }
                k += 1
            }
            guard path.count * 10 >= strips * 3 else { continue }
            var line: [Match] = []
            for step in [path.count - 1, 1, 2, 3, 5, 8, 13, 21, 34] where step < path.count { for i in 0..<path.count - step {
                let a = path[i], b = path[i + step]
                line.append(Match(left: (Float(a.k) + 0.5) / Float(strips), right: (Float(b.k) + 0.5) / Float(strips), row: (a.y + b.y) / 2 / Float(height), shift: b.y - a.y, trust: 12, sure: true))
            } }
            let first = path[0], last = path.last!, slope = (last.y - first.y) / Float(last.k - first.k)
            let bow = path.map { abs($0.y - first.y - slope * Float($0.k - first.k)) }.max()!
            result.append(Rule(matches: line, isBent: bow > 0.004 * Float((last.k - first.k) * stripWidth)))
        } }
        return result
    }

    /// Glatte Fläche, die die gemessenen Verschiebungen möglichst gut erklärt; Ausreißer gegenüber `field` zählen kaum.
    private static func solve(_ matches: [Match], from field: [Float], tolerance: Float, _ detail: Detail) -> [Float]? {
        let across = detail.across, down = detail.down, n = across * down
        var matrix = [Double](repeating: 0, count: n * n), side = [Double](repeating: 0, count: n)
        func add(_ entries: [(Int, Float)], _ target: Float, _ weight: Float) {
            for (i, a) in entries { side[i] += Double(a * target * weight); for (j, b) in entries where j <= i { matrix[i * n + j] += Double(a * b * weight) } }
        }
        var total: Float = 0
        for match in matches {
            let (l, a) = spline(match.left, across), (r, b) = spline(match.right, across), (j, c) = spline(match.row, down)
            var entries: [(Int, Float)] = [], value: Float = 0
            entries.reserveCapacity(32)
            for y in 0..<4 { let row = (j + y) * across; for x in 0..<4 { entries.append((row + r + x, b[x] * c[y])); entries.append((row + l + x, -a[x] * c[y])) } }
            for (i, w) in entries { value += field[i] * w }
            let near = match.right - match.left < 3.5 / Float(detail.strips), off = (value - match.shift) / (near ? max(tolerance, detail.radius > 14 ? 4 : 5) : tolerance), weight = match.sure ? match.trust : match.trust / ((1 + off * off) * (1 + off * off))
            if !match.sure { total += weight }
            add(entries, match.shift, weight)
        }
        total = max(total, Float(matches.count) * 0.05)
        guard total > 0 else { return nil }
        // Krümmung kostet, dazu ein schwacher Halt an der schon geraden Lage; der Papierrand oben und unten bleibt fest.
        let smooth = total * detail.smooth
        for y in 0..<down { for x in 0..<across {
            let i = y * across + x
            add([(i, 1)], 0, total * 0.00002)
            if y == 1 || y == down - 2 { add([(i - across, 1.0 / 6), (i, 4.0 / 6), (i + across, 1.0 / 6)], 0, total * 0.002) }
            if x > 0, x < across - 1 { add([(i - 1, 1), (i, -2), (i + 1, 1)], 0, smooth) }
            if y > 0, y < down - 1 { add([(i - across, 1), (i, -2), (i + across, 1)], 0, smooth) }
            if y > 0 { add([(i - across, 1), (i, -1)], 0, smooth * 0.1) }
        } }
        // Cholesky; entfernte Stützwerte hängen nicht zusammen, die Matrix ist ein schmales Band.
        let band = 4 * across
        for i in 0..<n { for j in max(i - band, 0)...i {
            var sum = matrix[i * n + j]
            for k in max(i - band, 0)..<max(j, max(i - band, 0)) { sum -= matrix[i * n + k] * matrix[j * n + k] }
            if i == j { guard sum > 0 else { return nil }; matrix[i * n + i] = sum.squareRoot() } else { matrix[i * n + j] = sum / matrix[j * n + j] }
        } }
        for i in 0..<n { for k in max(i - band, 0)..<i { side[i] -= matrix[i * n + k] * side[k] }; side[i] /= matrix[i * n + i] }
        for i in (0..<n).reversed() { for k in i + 1..<max(min(i + band + 1, n), i + 1) { side[i] -= matrix[k * n + i] * side[k] }; side[i] /= matrix[i * n + i] }
        return side.map(Float.init)
    }

    private static func detail(_ profile: [Float], _ radius: Int) -> [Float] {
        let n = profile.count
        var sums: [Float] = [0]
        for value in profile { sums.append(sums.last! + value) }
        let flat = profile.indices.map { y -> Float in let a = max(y - radius, 0), b = min(y + radius + 1, n); return (sums[b] - sums[a]) / Float(b - a) - profile[y] }
        return flat.indices.map { (flat[max($0 - 1, 0)] + 2 * flat[$0] + flat[min($0 + 1, n - 1)]) / 4 }
    }
}
