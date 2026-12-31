import CoreGraphics
import Foundation

/// Alle Blätter des laufenden Scans, an ihrem Inhalt wiedererkennbar.
actor SheetMemory {
    /// Je Seite bis zu zwei: aus dem Kamerabild kurz vor der Aufnahme und aus dem fertigen Foto.
    private var prints: [UUID: [SheetPrint]] = [:]
    private var pages: Set<UUID> = []

    /// Gelöschte Seiten geben ihr Blatt wieder frei.
    func setPages(_ ids: Set<UUID>) { pages = ids; prints = prints.filter { ids.contains($0.key) } }

    func learn(_ print: SheetPrint, for id: UUID) { if pages.contains(id) { prints[id, default: []].append(print) } }

    func verdict(on print: SheetPrint) -> SheetPrint.Verdict {
        var result = pages.allSatisfy { prints[$0] != nil } ? SheetPrint.Verdict.new : .unclear
        for old in prints.values.joined() {
            switch print.verdict(against: old) {
            case .same: return .same
            case .unclear: result = .unclear
            case .new: break
            }
        }
        return result
    }
}

/// Entscheidet, wann die Kamera den Inhalt eines Blatts liest und ob die Automatik es aufnehmen darf.
struct SheetCheck {
    enum Decision { case hold, release }
    private var isAllowed = false, isReading = false
    /// Seit Beginn des Lesens bewegt: Das Ergebnis gehört nicht mehr zu dem, was jetzt im Bild liegt.
    private var isOutdated = false
    private var wasHeld = false, lastProgress = 0.0
    private var tries = 0, others = 0
    private var started: Double?, lastRead = -Double.infinity
    /// Kurz vor der Aufnahme gelesen; gehört danach zur neuen Seite.
    private(set) var print: SheetPrint?

    /// Liegt die Seite ruhig oder gilt sie als aufgenommen, wird gelesen. `progress` und `isHeld` kommen vom Auslöser.
    mutating func wantsRead(at time: Double, progress: Double, isHeld: Bool) -> Bool {
        if isHeld != wasHeld || progress == 0 && !isHeld || progress < lastProgress - 0.2 {
            started = nil; isAllowed = false; isOutdated = isReading; tries = 0; others = 0; print = nil
        }
        wasHeld = isHeld; lastProgress = progress
        if !isHeld, progress >= 0.25, started == nil { started = time }
        guard !isReading, isHeld ? time - lastRead > 1.2 : progress >= 0.25 && !isAllowed else { return false }
        isReading = true; isOutdated = false; lastRead = time
        return true
    }

    /// `print` ist nil, wenn sich das Bild nicht lesen ließ.
    mutating func didRead(_ print: SheetPrint?, _ verdict: SheetPrint.Verdict) -> Decision? {
        isReading = false
        guard let print, !isOutdated else { return nil }
        if wasHeld {
            // Ein anderes Blatt an derselben Stelle. Nur mit genug Text, denn leere Blätter sind nicht zu unterscheiden.
            others = verdict == .new && print.words.count >= SheetPrint.few ? others + 1 : 0
            guard others >= 2 else { return nil }
            others = 0
            return .release
        }
        self.print = print
        switch verdict {
        case .same: return .hold
        case .new: isAllowed = true
        // Ähnliche Blätter und verwackelte Bilder: bis zu dreimal hinsehen, dann aufnehmen.
        case .unclear: tries += 1; isAllowed = tries >= 3
        }
        return nil
    }

    /// Dauert das Lesen zu lange, geht die Aufnahme vor.
    func allowsCapture(at time: Double) -> Bool { isAllowed || started.map { time - $0 > 4 } ?? true }

    mutating func didCapture() { let wasReading = isReading; self = SheetCheck(); isReading = wasReading; isOutdated = wasReading }
}
