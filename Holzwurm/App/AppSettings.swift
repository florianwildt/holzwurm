import Foundation
import Observation

enum FlashSetting: String, CaseIterable { case auto, on, off }
enum StartScreen: String, CaseIterable { case camera, documents }

enum SortKey: String, CaseIterable {
    case date, name, type, issuer, size
    /// Datum beginnt mit dem Neuesten, Größe mit dem Größten, alles andere mit A.
    var startsAscending: Bool { self != .date && self != .size }
}

/// Reihenfolge der Dokumentenliste.
struct DocumentSort: Equatable {
    var key = SortKey.date
    var isAscending = false

    /// Eine erneute Wahl kehrt die Reihenfolge um.
    mutating func choose(_ new: SortKey) { isAscending = new == key ? !isAscending : new.startsAscending; key = new }

    /// `results` liegen nach Datum, das Neueste zuerst. Dokumente ohne Typ oder Unternehmen stehen immer am Ende.
    func sorted(_ results: [SearchResult]) -> [SearchResult] {
        switch key {
        case .date: isAscending ? results.reversed() : results
        case .size: results.sorted { isAscending ? $0.entry.byteCount < $1.entry.byteCount : $0.entry.byteCount > $1.entry.byteCount }
        case .name: byText(results) { $0.name }
        case .type: byText(results) { $0.type?.title }
        case .issuer: byText(results) { $0.issuer }
        }
    }

    private func byText(_ results: [SearchResult], _ text: (DocumentEntry) -> String?) -> [SearchResult] {
        results.map { (result: $0, text: text($0.entry)) }.sorted { first, second in
            guard let a = first.text, let b = second.text else { return first.text != nil && second.text == nil }
            return a.localizedStandardCompare(b) == (isAscending ? .orderedAscending : .orderedDescending)
        }.map(\.result)
    }
}

/// Merkt sich das letzte Setup dauerhaft.
@MainActor @Observable final class AppSettings {
    private let store = UserDefaults.standard
    var capturesAutomatically: Bool { didSet { store.set(capturesAutomatically, forKey: "capturesAutomatically") } }
    var color: PageColor { didSet { store.set(color.rawValue, forKey: "color") } }
    var flash: FlashSetting { didSet { store.set(flash.rawValue, forKey: "flash") } }
    var compression: Compression { didSet { store.set(compression.rawValue, forKey: "compression") } }
    var fillsCorners: Bool { didSet { store.set(fillsCorners, forKey: "fillsCorners") } }
    var copiesToCloud: Bool { didSet { store.set(copiesToCloud, forKey: "copiesToCloud") } }
    var startScreen: StartScreen { didSet { store.set(startScreen.rawValue, forKey: "startScreen") } }
    /// Die Automatik nimmt ein Blatt, das im laufenden Scan schon vorkommt, nicht noch einmal auf.
    var avoidsDuplicates: Bool { didSet { store.set(avoidsDuplicates, forKey: "avoidsDuplicates") } }
    var keepsOriginals: Bool { didSet { store.set(keepsOriginals, forKey: "keepsOriginals") } }

    var sort: DocumentSort { didSet { store.set(sort.key.rawValue, forKey: "sortKey"); store.set(sort.isAscending, forKey: "sortIsAscending") } }

    /// Ohne iCloud-Anmeldung bleiben Scans auf dem iPhone; die Kopie folgt, sobald iCloud verfügbar ist.
    static var cloudIsAvailable: Bool { FileManager.default.ubiquityIdentityToken != nil }
    var usesCloud: Bool { copiesToCloud && Self.cloudIsAvailable }

    init() {
        store.register(defaults: ["capturesAutomatically": false, "compression": Compression.balanced.rawValue, "fillsCorners": true, "copiesToCloud": true, "keepsOriginals": true, "avoidsDuplicates": true])
        capturesAutomatically = store.bool(forKey: "capturesAutomatically")
        color = store.string(forKey: "color").flatMap(PageColor.init) ?? .color
        flash = store.string(forKey: "flash").flatMap(FlashSetting.init) ?? .auto
        // Die frühere vierte Stufe „Sehr scharf“ gilt jetzt als „Groß“.
        compression = Compression(rawValue: min(store.integer(forKey: "compression"), Compression.sharp.rawValue)) ?? .balanced
        fillsCorners = store.bool(forKey: "fillsCorners")
        copiesToCloud = store.bool(forKey: "copiesToCloud")
        startScreen = store.string(forKey: "startScreen").flatMap(StartScreen.init) ?? .camera
        avoidsDuplicates = store.bool(forKey: "avoidsDuplicates")
        keepsOriginals = store.bool(forKey: "keepsOriginals")
        sort = DocumentSort(key: store.string(forKey: "sortKey").flatMap(SortKey.init) ?? .date, isAscending: store.bool(forKey: "sortIsAscending"))
    }
}
