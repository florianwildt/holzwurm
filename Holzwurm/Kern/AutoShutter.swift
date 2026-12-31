import CoreGraphics

/// Entscheidet, wann eine Seite ruhig genug für die automatische Aufnahme liegt. Zittert die Erkennung zwischen zwei Umrissen oder
/// setzt sie kurz aus, zählt jeder Umriss für sich weiter; nur wenn die Kamera sich bewegt, beginnt die Zählung neu.
struct AutoShutter {
    /// 0 bis 1; bei 1 wird aufgenommen.
    private(set) var progress = 0.0
    private var sightings: [(quad: Quad, weight: Double, age: Int)] = []
    /// So viele sichere Funde derselben Lage genügen.
    private let needed = 7.0

    /// Umrisse der zuletzt aufgenommenen Seite; leer, sobald die nächste kommen darf.
    private var captured: [Quad] = []
    private var elsewhere = 0, missing = 0

    mutating func reset() { self = AutoShutter() }

    /// Nach jeder Aufnahme, auch von Hand: Dieselbe Seite kommt nicht noch einmal.
    mutating func didCapture() {
        captured = sightings.map(\.quad)
        sightings = []; progress = 0; elsewhere = 0; missing = 0
    }

    /// Springt die Erkennung, ändern sich meist nur ein oder zwei Ecken; bewegt sich die Seite, wandern mindestens drei.
    private static func moved(from old: Quad, to new: Quad) -> Bool {
        zip(new.aligned(to: old).corners, old.corners).map { hypot($0.x - $1.x, $0.y - $1.y) }.sorted()[1] > 0.06
    }

    /// `isFocusing`: Während die Kamera scharfstellt, wird nicht weitergezählt.
    mutating func update(_ finding: CornerDetector.Finding?, isFocusing: Bool = false) {
        if !captured.isEmpty {
            // Weiter erst, wenn die Seite verschwindet oder deutlich woanders liegt; ein einzelner springender Fund reicht nicht.
            missing = finding == nil ? missing + 1 : 0
            if let finding { elsewhere = captured.contains { !Self.moved(from: $0, to: finding.quad) } ? 0 : elsewhere + 1 }
            guard missing >= 3 || elsewhere >= 3 else { return }
            captured = []
        }
        for i in sightings.indices { sightings[i].age += 1 }
        sightings.removeAll { $0.age > 4 }
        if let finding, finding.quad.area > 0.08 {
            // Unsichere Funde zählen weniger, etwa auf einem Stapel weißer Blätter; dort dauert es etwas länger.
            let weight = isFocusing ? 0 : finding.confidence > 0.8 ? 1 : finding.confidence > 0.65 ? 0.5 : 0
            let match = sightings.indices.filter { finding.quad.aligned(to: sightings[$0].quad).distance(to: sightings[$0].quad) < 0.018 }.max { sightings[$0].weight < sightings[$1].weight }
            if let match { sightings[match] = (finding.quad, sightings[match].weight + weight, 0) } else { sightings.append((finding.quad, 0, 0)) }
        }
        progress = min((sightings.map(\.weight).max() ?? 0) / needed, 1)
    }
}
