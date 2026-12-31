import CoreGraphics
import Vision

/// Lage der gedruckten Zeilen im Foto. Sie verrät das oberste Blatt auch dann, wenn seine Ecken auf anderem Papier liegen:
/// Seine Kanten laufen etwa in Schriftrichtung und schneiden keine Zeile.
struct PrintedLines: Sendable {
    /// Ecken jeder Zeile in Leserichtung: oben links, oben rechts, unten rechts, unten links; Werte von 0 bis 1.
    private let boxes: [[CGPoint]]

    private init(boxes: [[CGPoint]]) { self.boxes = boxes }

    init(in image: CGImage) async {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        boxes = ((try? await ImageRequestHandler(image).perform(request)) ?? []).filter { ($0.topCandidates(1).first?.string.count ?? 0) >= 4 }.map { line in
            [line.topLeft, line.topRight, line.bottomRight, line.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) }
        }
    }

    var count: Int { boxes.count }

    /// Alle Zeilen, dazu ohne die unterste, ohne die oberste und ohne beide: Liegt ein Blatt darunter fast parallel, gehört eine
    /// dieser Zeilen oft zu ihm.
    func portions(angle: CGFloat, width w: CGFloat, height h: CGFloat) -> [PrintedLines] {
        let sorted = boxes.sorted { a, b in
            func down(_ p: [CGPoint]) -> CGFloat { p.reduce(0) { $0 - $1.x * w * sin(angle) + $1.y * h * cos(angle) } }
            return down(a) < down(b)
        }
        return [sorted, sorted.dropLast(), Array(sorted.dropFirst()), sorted.dropFirst().dropLast()].map { PrintedLines(boxes: Array($0)) }.filter { $0.boxes.count >= 2 }
    }

    func points(width w: CGFloat, height h: CGFloat) -> [CGPoint] { boxes.joined().map { CGPoint(x: $0.x * w, y: $0.y * h) } }

    /// Läuft eine Seite des Vierecks quer durch eine Zeile, ist es nicht das oberste Blatt. Beide Enden müssen dafür wenigstens
    /// eine halbe Zeilenhöhe von der Kante entfernt sein.
    func areCut(by quad: Quad, width w: CGFloat, height h: CGFloat) -> Bool {
        let corners = quad.corners.map { CGPoint(x: $0.x * w, y: $0.y * h) }
        func depth(_ p: CGPoint) -> CGFloat {
            (0..<4).map { i in
                let a = corners[i], b = corners[(i + 1) % 4]
                return ((b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)) / max(hypot(b.x - a.x, b.y - a.y), 0.001)
            }.min()!
        }
        return boxes.contains { box in
            let p = box.map { CGPoint(x: $0.x * w, y: $0.y * h) }, half = hypot(p[3].x - p[0].x, p[3].y - p[0].y) / 2
            let ends = [depth(CGPoint(x: (p[0].x + p[3].x) / 2, y: (p[0].y + p[3].y) / 2)), depth(CGPoint(x: (p[1].x + p[2].x) / 2, y: (p[1].y + p[2].y) / 2))]
            return ends.max()! > half && ends.min()! < -half
        }
    }

    /// Nur die Zeilen, die zusammen den größten gleich ausgerichteten Text bilden, samt ihrer Richtung. Halb verdeckte Zeilen der
    /// Blätter darunter fallen weg; Vision zieht sie oft ein Stück über die Papierkante.
    func mainText(width w: CGFloat, height h: CGFloat, tolerance: CGFloat = 0.11) -> (lines: PrintedLines, angle: CGFloat)? {
        let lines = boxes.map { box -> (angle: CGFloat, length: CGFloat, box: [CGPoint]) in
            let p = box.map { CGPoint(x: $0.x * w, y: $0.y * h) }
            return (atan2(p[1].y - p[0].y, p[1].x - p[0].x), hypot(p[1].x - p[0].x, p[1].y - p[0].y), box)
        }
        func apart(_ a: CGFloat, _ b: CGFloat) -> CGFloat { abs(atan2(sin(a - b), cos(a - b))) }
        // Kurze Zeilen haben eine zu ungenaue Richtung, sie könnten vom Blatt darunter stammen.
        let long = lines.filter { $0.length > 0.07 * max(w, h) }, groups = long.map { line in long.filter { apart($0.angle, line.angle) < tolerance } }
        guard let group = groups.max(by: { $0.reduce(0) { $0 + $1.length } < $1.reduce(0) { $0 + $1.length } }), group.count >= 2 else { return nil }
        let x = group.reduce(0) { $0 + $1.length * cos($1.angle) }, y = group.reduce(0) { $0 + $1.length * sin($1.angle) }
        return (PrintedLines(boxes: group.map(\.box)), atan2(y, x))
    }
}

extension EdgeBitmap {
    /// Blätter um den Text herum: Auf jeder Seite werden die Geraden mit der durchgehendsten Kante gesucht und zu Vierecken verbunden.
    func sheets(around points: [CGPoint], angle textAngle: CGFloat) -> [Quad] {
        struct Border { var origin: CGPoint, direction: CGPoint, sums: [Float], score: Float, offset: Int, turn: Int }
        let w = CGFloat(width), h = CGFloat(height), step: CGFloat = 12, limit = Int(0.45 * max(w, h) / 3)
        func along(_ p: CGPoint, _ d: CGPoint) -> CGFloat { p.x * d.x + p.y * d.y }
        let sides = (0..<4).map { side -> [Border] in
            var found: [Border] = []
            for turn in -12...12 {
                // Das Papier liegt in Laufrichtung rechts, `out` zeigt vom Text weg.
                let angle = textAngle + (CGFloat(side) * 90 + CGFloat(turn)) * .pi / 180, d = CGPoint(x: cos(angle), y: sin(angle)), out = CGPoint(x: d.y, y: -d.x)
                let hull = points.map { along($0, out) }.max()!, from = points.map { along($0, d) }.min()!, to = points.map { along($0, d) }.max()!
                let first = Int((from / step).rounded(.down)), last = Int((to / step).rounded(.up)), reach = Int(max(w, h) / step)
                for offset in 1..<limit {
                    let o = hull + CGFloat(offset) * 3
                    func strength(_ k: Int) -> Float {
                        let c = CGPoint(x: d.x * CGFloat(k) * step + out.x * o, y: d.y * CGFloat(k) * step + out.y * o)
                        guard c.x > 0, c.y > 0, c.x < w, c.y < h else { return 0 }
                        var inner: Float = 0, outer: Float = 0
                        for t in [-6, -2, 2, 6] as [CGFloat] { for e in [3, 5] as [CGFloat] {
                            inner += color(c.x + d.x * t - out.x * e, c.y + d.y * t - out.y * e).sum()
                            outer += color(c.x + d.x * t + out.x * e, c.y + d.y * t + out.y * e).sum()
                        } }
                        let difference = (inner - outer) / 24
                        return difference < 2 ? 0 : min(difference, 4) / 4
                    }
                    // Neben dem Text muss die Kante fast durchgehend zu sehen sein.
                    let score = (first...last).reduce(0) { $0 + strength($1) } / Float(last - first + 1)
                    guard score > 0.5 else { continue }
                    var sums: [Float] = [0]
                    for k in -reach...2 * reach { sums.append(sums.last! + strength(k)) }
                    found.append(Border(origin: CGPoint(x: out.x * o - d.x * CGFloat(reach) * step, y: out.y * o - d.y * CGFloat(reach) * step), direction: d, sums: sums, score: score, offset: offset, turn: turn))
                }
            }
            var kept: [Border] = []
            for border in found.sorted(by: { $0.score > $1.score }) where kept.count < 14 && !kept.contains(where: { abs($0.offset - border.offset) < 5 && abs($0.turn - border.turn) < 3 }) { kept.append(border) }
            return kept
        }
        guard sides.allSatisfy({ !$0.isEmpty }) else { return [] }
        func crossing(_ a: Border, _ b: Border) -> CGPoint? {
            let cross = a.direction.x * b.direction.y - a.direction.y * b.direction.x
            guard abs(cross) > 0.3 else { return nil }
            let t = ((b.origin.x - a.origin.x) * b.direction.y - (b.origin.y - a.origin.y) * b.direction.x) / cross
            let p = CGPoint(x: a.origin.x + t * a.direction.x, y: a.origin.y + t * a.direction.y)
            return p.x > -0.01 * w && p.y > -0.01 * h && p.x < 1.01 * w && p.y < 1.01 * h ? p : nil
        }
        func share(_ border: Border, _ a: CGPoint, _ b: CGPoint) -> Float {
            func index(_ p: CGPoint) -> Int { min(max(Int((along(p, border.direction) - along(border.origin, border.direction)) / step), 0), border.sums.count - 1) }
            let from = index(a), to = index(b)
            return to - from < 4 ? 0 : (border.sums[to] - border.sums[from]) / Float(to - from)
        }
        var found: [(quad: Quad, score: Float)] = []
        for top in sides[0] { for right in sides[1] {
            guard let b = crossing(top, right) else { continue }
            for bottom in sides[2] {
                guard let c = crossing(right, bottom) else { continue }
                for left in sides[3] {
                    guard let d = crossing(bottom, left), let a = crossing(left, top) else { continue }
                    let shares = [share(top, a, b), share(right, b, c), share(bottom, c, d), share(left, d, a)], score = shares.min()! + shares.reduce(0, +) / 4
                    guard score > 1.1 else { continue }
                    found.append((CornerDetector.ordered([a, b, c, d].map { CGPoint(x: $0.x / w, y: $0.y / h) }), score))
                }
            }
        } }
        // Weiß auf Weiß ist die richtige Kante oft die schwächere. Deshalb zählt hier schon, ob die Form zu einem Blatt passt.
        let shaped = found.sorted { $0.score > $1.score }.prefix(3000).map { (quad: $0.quad, score: CGFloat($0.score) - 2 * PageStack.misfit($0.quad.corners, self)) }
        var kept: [Quad] = []
        for entry in shaped.sorted(by: { $0.score > $1.score }) where !kept.contains(where: { $0.distance(to: entry.quad) < 0.012 }) {
            kept.append(entry.quad)
            if kept.count == 12 { break }
        }
        return kept
    }
}
