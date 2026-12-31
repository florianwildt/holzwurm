import CoreGraphics

/// Wie scharf eine Seite abgebildet ist: An scharfen Kanten, meist Buchstaben, geschieht fast der ganze Helligkeitssprung von
/// einem Bildpunkt zum nächsten, an unscharfen verteilt er sich. Gemessen in Messung/README.md, „Fünfte Reihe“.
enum Sharpness {
    /// Grenze für Kamerabilder mit rund 1440 Punkten langer Seite. Bewusst niedrig, damit nur deutliche Unschärfe aufhält.
    static let liveLimit: CGFloat = 0.45
    /// Grenze für fertige Fotos, auf 2000 Punkte verkleinert.
    static let photoLimit: CGFloat = 0.5

    /// 0 bis 1; nil, wenn auf der Seite zu wenig steht, um es zu beurteilen.
    static func measure(_ quad: Quad, in gray: GrayBitmap) -> CGFloat? {
        let projection = Projection(quad.corners), dx = 1 / CGFloat(gray.width), dy = 1 / CGFloat(gray.height), n = 100
        var found: [CGFloat] = [], values = [CGFloat](repeating: 0, count: 15)
        for i in 0..<n { for j in 0..<n {
            let p = projection.image(CGPoint(x: 0.06 + 0.88 * CGFloat(i) / CGFloat(n - 1), y: 0.06 + 0.88 * CGFloat(j) / CGFloat(n - 1)))
            for isAcross in [true, false] {
                for k in 0..<15 { let d = CGFloat(k - 7); values[k] = gray.value(at: isAcross ? CGPoint(x: p.x + d * dx, y: p.y) : CGPoint(x: p.x, y: p.y + d * dy)) }
                let range = values.max()! - values.min()!
                guard range > 30 else { continue }
                var steepest: CGFloat = 0
                for k in 1..<15 { steepest = max(steepest, abs(values[k] - values[k - 1])) }
                found.append(steepest / range)
            }
        } }
        guard found.count >= 100 else { return nil }
        found.sort()
        return found[found.count * 3 / 4]
    }
}
