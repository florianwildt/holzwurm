import CoreGraphics

/// Beruhigt den Live-Rahmen: folgt Bewegungen der Kamera zügig, dämpft zitternde Ecken und übergeht einzelne Fehltreffer.
struct QuadTracker {
    private(set) var shown: Quad?
    /// Abweichender Fund, der sich erst bestätigen muss, und wie oft er schon in Folge kam.
    private var candidate: (quad: Quad, count: Int)?
    private var missing = 0

    mutating func update(_ found: Quad?) -> Quad? {
        guard let found else {
            candidate = nil
            missing += 1
            // Einzelne Bilder ohne Fund, etwa beim Scharfstellen, lassen den Rahmen nicht blinken.
            if missing > 4 { shown = nil }
            return shown
        }
        missing = 0
        guard let shown else {
            if confirmed(found, times: 2) { self.shown = found }
            return self.shown
        }
        let quad = found.aligned(to: shown), move = Self.shift(from: shown, to: quad)
        // Die Kamera bewegt alle Ecken gemeinsam. Verspringt dagegen die Form, war es meist ein Fehltreffer.
        if Self.change(from: shown, to: quad, move) > 0.07 {
            if confirmed(quad, times: 3) { self.shown = quad }
            return self.shown
        }
        candidate = nil
        let follow = min(0.25 + hypot(move.x, move.y) * 16, 0.9)
        self.shown = Quad(corners: zip(shown.corners, quad.corners).map { old, new in
            let x = new.x - old.x - move.x, y = new.y - old.y - move.y, adapt = min(0.15 + hypot(x, y) * 5, 0.45)
            return CGPoint(x: old.x + move.x * follow + x * adapt, y: old.y + move.y * follow + y * adapt)
        })
        return self.shown
    }

    private mutating func confirmed(_ quad: Quad, times: Int) -> Bool {
        var count = 1
        if let candidate {
            let aligned = quad.aligned(to: candidate.quad)
            if Self.change(from: candidate.quad, to: aligned, Self.shift(from: candidate.quad, to: aligned)) < 0.04 { count = candidate.count + 1 }
        }
        candidate = count >= times ? nil : (quad, count)
        return count >= times
    }

    /// Gemeinsame Verschiebung; der Median lässt sich von einer einzelnen verirrten Ecke nicht täuschen.
    private static func shift(from old: Quad, to new: Quad) -> CGPoint {
        func median(_ values: [CGFloat]) -> CGFloat { let sorted = values.sorted(); return (sorted[1] + sorted[2]) / 2 }
        return CGPoint(x: median(zip(old.corners, new.corners).map { $1.x - $0.x }), y: median(zip(old.corners, new.corners).map { $1.y - $0.y }))
    }

    /// Größte Bewegung einer Ecke über die gemeinsame Verschiebung hinaus.
    private static func change(from old: Quad, to new: Quad, _ move: CGPoint) -> CGFloat {
        zip(old.corners, new.corners).map { hypot($1.x - $0.x - move.x, $1.y - $0.y - move.y) }.max() ?? 1
    }
}

extension Quad {
    /// Dieselben Ecken in der Zählung, die am besten zu `other` passt; bei gedrehten Seiten wechselt sonst die erste Ecke.
    func aligned(to other: Quad) -> Quad {
        func total(_ quad: Quad) -> CGFloat { zip(quad.corners, other.corners).reduce(0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) } }
        return (0..<4).map { start in Quad(corners: (0..<4).map { corners[(start + $0) % 4] }) }.min { total($0) < total($1) } ?? self
    }
}
