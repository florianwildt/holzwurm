import CoreGraphics

/// Vier Ecken einer Seite in Bildkoordinaten von 0 bis 1, Ursprung oben links. Reihenfolge: oben links, oben rechts,
/// unten rechts, unten links.
struct Quad: Equatable, Codable, Sendable {
    var corners: [CGPoint]
    /// Gewölbte Seitenlinien: Abstand von der geraden Verbindung an gleichmäßig verteilten Stellen, je Seite von oben links im
    /// Uhrzeigersinn. Gemessen in der entzerrten Seite (Breite und Höhe je 1), positiv nach außen; nil bei geraden Seiten.
    /// Weil die Werte an den Ecken hängen, wandert die Wölbung beim Verschieben einer Ecke mit.
    var bends: [[CGFloat]]?
    static let full = Quad(corners: [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)])

    var area: CGFloat {
        abs((0..<4).reduce(0) { sum, i in
            let a = corners[i], b = corners[(i + 1) % 4]
            return sum + a.x * b.y - b.x * a.y
        }) / 2
    }

    /// Alle Ecken knicken in dieselbe Richtung ab; überkreuzte oder eingedrückte Vierecke lassen sich nicht entzerren.
    var isConvex: Bool {
        let signs = (0..<4).map { i -> CGFloat in
            let a = corners[i], b = corners[(i + 1) % 4], c = corners[(i + 2) % 4]
            return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
        }
        return signs.allSatisfy { $0 > 0.0001 }
    }

    var center: CGPoint {
        CGPoint(x: corners.reduce(0) { $0 + $1.x } / 4, y: corners.reduce(0) { $0 + $1.y } / 4)
    }

    /// Größter Abstand zweier zusammengehöriger Ecken.
    func distance(to other: Quad) -> CGFloat {
        zip(corners, other.corners).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 1
    }

    /// Dasselbe Viereck, nachdem das Bild in Vierteldrehungen im Uhrzeigersinn gedreht wurde.
    func rotated(_ quarterTurns: Int) -> Quad {
        let turns = ((quarterTurns % 4) + 4) % 4
        var quad = self
        for _ in 0..<turns {
            let turned = quad.corners.map { CGPoint(x: 1 - $0.y, y: $0.x) }
            quad.corners = [turned[3], turned[0], turned[1], turned[2]]
            if let bends = quad.bends { quad.bends = [bends[3], bends[0], bends[1], bends[2]] }
        }
        return quad
    }

    // MARK: Wölbung

    var straight: Quad { Quad(corners: corners) }

    private func bend(_ side: Int, _ t: CGFloat) -> CGFloat {
        guard let values = bends?[side], values.count > 1 else { return 0 }
        let position = min(max(t, 0), 1) * CGFloat(values.count - 1), index = min(Int(position), values.count - 2)
        return values[index] + (values[index + 1] - values[index]) * (position - CGFloat(index))
    }

    /// Stelle im Bild zu einer Stelle der fertigen Seite (0 bis 1, Ursprung oben links).
    func map(_ u: CGFloat, _ v: CGFloat) -> CGPoint { map(u, v, Projection(corners)) }

    func map(_ u: CGFloat, _ v: CGFloat, _ projection: Projection) -> CGPoint {
        guard bends != nil else { return projection.image(CGPoint(x: u, y: v)) }
        return projection.image(CGPoint(x: u + bend(1, v) * u - bend(3, 1 - v) * (1 - u), y: v + bend(2, 1 - u) * v - bend(0, u) * (1 - v)))
    }

    /// Umriss als geschlossener Linienzug.
    func outline(steps: Int = 32, always: Bool = false) -> [CGPoint] {
        guard always || bends != nil else { return corners }
        let projection = Projection(corners)
        return (0..<4).flatMap { side in (0..<steps).map { step -> CGPoint in
            let t = CGFloat(step) / CGFloat(steps)
            return switch side { case 0: map(t, 0, projection); case 1: map(1, t, projection); case 2: map(1 - t, 1, projection); default: map(0, 1 - t, projection) }
        } }
    }
}

/// Perspektive zwischen der entzerrten Seite (0 bis 1) und dem Viereck im Bild.
struct Projection {
    private let m: [CGFloat], inverse: [CGFloat]

    init(_ p: [CGPoint]) {
        let dx1 = p[1].x - p[2].x, dx2 = p[3].x - p[2].x, sx = p[0].x - p[1].x + p[2].x - p[3].x
        let dy1 = p[1].y - p[2].y, dy2 = p[3].y - p[2].y, sy = p[0].y - p[1].y + p[2].y - p[3].y
        let d = dx1 * dy2 - dx2 * dy1, g = (sx * dy2 - dx2 * sy) / d, h = (dx1 * sy - sx * dy1) / d
        let a = p[1].x - p[0].x + g * p[1].x, b = p[3].x - p[0].x + h * p[3].x, c = p[0].x
        let e = p[1].y - p[0].y + g * p[1].y, f = p[3].y - p[0].y + h * p[3].y, i = p[0].y
        m = [a, b, c, e, f, i, g, h, 1]
        inverse = [f - i * h, c * h - b, b * i - c * f, i * g - e, a - c * g, c * e - a * i, e * h - f * g, b * g - a * h, a * f - b * e]
    }

    /// Wahres Verhältnis von Höhe zu Breite des fotografierten Blatts. Nimmt die übliche Brennweite einer Handykamera (26 mm) an.
    func steepness(width: CGFloat, height: CGFloat) -> CGFloat {
        let (across, down) = edges(width, height)
        return (down * down).sum().squareRoot() / max((across * across).sum().squareRoot(), 0.000001)
    }

    /// Kosinus des Winkels zwischen Ober- und Seitenkante im Raum: 0 bei einem rechtwinkligen Blatt. Dieselbe Brennweite wie oben.
    func skew(width: CGFloat, height: CGFloat) -> CGFloat {
        let (across, down) = edges(width, height)
        return (across * down).sum() / max(((across * across).sum() * (down * down).sum()).squareRoot(), 0.000001)
    }

    /// Richtungen der Blattkanten im Raum; ihre Längen haben denselben Maßstab.
    private func edges(_ width: CGFloat, _ height: CGFloat) -> (across: SIMD3<Double>, down: SIMD3<Double>) {
        let focal = 26 / 43.27 * hypot(width, height)
        func edge(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> SIMD3<Double> { SIMD3((x - z / 2) * width / focal, (y - z / 2) * height / focal, z) }
        return (edge(m[0], m[3], m[6]), edge(m[1], m[4], m[7]))
    }

    func image(_ p: CGPoint) -> CGPoint { Self.apply(m, p) }
    func page(_ p: CGPoint) -> CGPoint { Self.apply(inverse, p) }
    private static func apply(_ m: [CGFloat], _ p: CGPoint) -> CGPoint {
        let z = m[6] * p.x + m[7] * p.y + m[8]
        return CGPoint(x: (m[0] * p.x + m[1] * p.y + m[2]) / z, y: (m[3] * p.x + m[4] * p.y + m[5]) / z)
    }
}
