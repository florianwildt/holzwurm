import CoreGraphics

/// Entscheidet, wann eine Seite ruhig genug für die automatische Aufnahme liegt. Zittert die Erkennung zwischen zwei Umrissen oder
/// setzt sie kurz aus, zählt jeder Umriss für sich weiter; nur wenn die Kamera sich bewegt, beginnt die Zählung neu.
struct AutoShutter {
    /// Was beim letzten Bild geschah, für das Protokoll der Aufnahme.
    enum Step: String, Sendable { case counting = "zählt", newPlace = "neue Lage", unsure = "unsicher", focusing = "stellt scharf", blurred = "unscharf", tooSmall = "zu klein", noPage = "kein Blatt", alreadyCaptured = "schon aufgenommen", sameSheet = "gleiches Blatt" }
    private(set) var step = Step.noPage
    /// 0 bis 1; bei 1 wird aufgenommen.
    private(set) var progress = 0.0
    private var sightings: [(quad: Quad, weight: Double, age: Int)] = []
    /// So viele sichere Funde derselben Lage genügen.
    private let needed = 7.0

    /// Umrisse der zuletzt aufgenommenen Seite; leer, sobald die nächste kommen darf.
    private var captured: [Quad] = []
    private var elsewhere = 0, missing = 0
    /// Von Hand aufgenommen, bevor eine Lage feststand: Die nächste gefundene ist dieselbe Seite.
    private var awaitsCaptured = false
    /// Am Inhalt als Blatt des laufenden Scans erkannt; gewartet wird wie nach einer Aufnahme.
    private var isSameSheet = false

    var isHeld: Bool { !captured.isEmpty }
    /// Ein schon gescanntes Blatt liegt im Bild.
    var holdsSameSheet: Bool { isSameSheet && (isHeld || awaitsCaptured) }

    mutating func reset() { self = AutoShutter() }

    /// Nach jeder Aufnahme, auch von Hand: Dieselbe Seite kommt nicht noch einmal.
    mutating func didCapture() {
        captured = sightings.map(\.quad); awaitsCaptured = captured.isEmpty; isSameSheet = false
        sightings = []; progress = 0; elsewhere = 0; missing = 0
    }

    /// Das Blatt im Bild ist schon im Scan.
    mutating func hold() { didCapture(); isSameSheet = true }

    /// An der Stelle der aufgenommenen Seite liegt jetzt eine andere.
    mutating func release() { captured = []; awaitsCaptured = false; isSameSheet = false }

    /// Springt die Erkennung, ändern sich meist nur ein oder zwei Ecken; bewegt sich die Seite, wandern mindestens drei.
    private static func moved(from old: Quad, to new: Quad) -> Bool {
        zip(new.aligned(to: old).corners, old.corners).map { hypot($0.x - $1.x, $0.y - $1.y) }.sorted()[1] > 0.06
    }

    /// Weiter erst, wenn die Seite verschwindet oder deutlich woanders liegt; ein einzelner springender Fund reicht nicht.
    private mutating func follow(_ finding: CornerDetector.Finding?) {
        missing = finding == nil ? missing + 1 : 0
        if let finding { elsewhere = captured.contains { !Self.moved(from: $0, to: finding.quad) } ? 0 : elsewhere + 1 }
        if missing >= 3 || elsewhere >= 3 { captured = [] }
    }

    /// Solange der genaue Blick läuft, zählt nur, ob die aufgenommene Seite weggeht. Sonst bleibt eine Bewegung in dieser Zeit
    /// unbemerkt, und die nächste Seite gilt als schon aufgenommen. Unsichere Funde springen auf Stapeln und zählen deshalb nicht.
    mutating func wait(_ quick: CornerDetector.Finding?) {
        guard !captured.isEmpty, let quick, quick.confidence > 0.95 else { return }
        follow(quick)
    }

    /// Während die Kamera scharfstellt oder die Seite unscharf ist, wird nicht weitergezählt.
    mutating func update(_ finding: CornerDetector.Finding?, isFocusing: Bool = false, isBlurred: Bool = false) {
        if awaitsCaptured {
            missing = finding == nil ? missing + 1 : 0
            if let finding { captured = [finding.quad]; awaitsCaptured = false } else if missing >= 3 { awaitsCaptured = false }
        }
        if !captured.isEmpty {
            follow(finding)
            guard captured.isEmpty else { step = isSameSheet ? .sameSheet : .alreadyCaptured; return }
        }
        for i in sightings.indices { sightings[i].age += 1 }
        sightings.removeAll { $0.age > 4 }
        step = finding == nil ? .noPage : .tooSmall
        if let finding, finding.quad.area > 0.08 {
            // Unsichere Funde zählen weniger, etwa auf einem Stapel weißer Blätter; dort dauert es etwas länger.
            let weight = isFocusing || isBlurred ? 0 : finding.confidence > 0.8 ? 1 : finding.confidence > 0.65 ? 0.5 : 0
            let match = sightings.indices.filter { finding.quad.aligned(to: sightings[$0].quad).distance(to: sightings[$0].quad) < 0.018 }.max { sightings[$0].weight < sightings[$1].weight }
            if let match { sightings[match] = (finding.quad, sightings[match].weight + weight, 0) } else { sightings.append((finding.quad, 0, 0)) }
            step = isFocusing ? .focusing : isBlurred ? .blurred : weight == 0 ? .unsure : match == nil ? .newPlace : .counting
        }
        progress = min((sightings.map(\.weight).max() ?? 0) / needed, 1)
    }
}
