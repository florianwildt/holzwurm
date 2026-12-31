import Foundation
import Observation
import PDFKit
import UIKit

struct DocumentEntry: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var fileName: String
    var type: DocumentType?
    var issuer: String?
    var date: Date
    var byteCount: Int
    /// Zählt neue Fassungen der Seiten; daran erkennt `PageTexts` veraltete Texte.
    var textRevision: Int?
    /// Dateiname im eigenen iCloud-Ordner und im Favoriten; nil, solange dort nichts liegt.
    var cloudName: String?
    var favoriteID: UUID?
    var favoriteName: String?
    var needsCloudCopy = false
    var needsFavoriteCopy = false
    /// Kopien in früheren Ordnern, die verschwinden, sobald das Dokument am neuen Ort liegt.
    var formerCopies: [FavoriteCopy]?
    /// Die Texterkennung ist an mindestens einer Seite gescheitert und wird nachgeholt; nil, wenn alles gelesen ist.
    var needsText: Bool?
    /// Ungelesene Seiten, die beim Nachholen gedreht werden dürfen, gezählt ab 0. Von Hand gedrehte fehlen; bei älteren Einträgen nil, dann wird nichts gedreht.
    var turnablePages: [Int]?
    /// Nil, wenn zu diesem Dokument keine Originalfotos abgelegt sind.
    var originals: OriginalsPlace?

    var name: String { (fileName as NSString).deletingPathExtension }
    var url: URL { FolderAccess.localFolder.appendingPathComponent(fileName) }
    /// Kurzer Titel für die Liste.
    var title: String { [type?.title, issuer].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? name }
}

struct FavoriteCopy: Codable, Equatable, Sendable { var favoriteID: UUID; var fileName: String }

extension String { var nonEmpty: String? { isEmpty ? nil : self } }

struct SearchResult: Identifiable, Equatable, Sendable {
    var entry: DocumentEntry
    var hit: TextSearch.Hit?
    var id: UUID { entry.id }
}

/// Alle gesicherten Dokumente: PDFs liegen sichtbar in „Dateien“, der Suchindex in der App.
@MainActor @Observable final class Library {
    private(set) var entries: [DocumentEntry] = []
    private(set) var favorites: [Favorite] = []
    var problem: String?
    @ObservationIgnored private var knownIssuers: DocumentReader.KnownIssuers = [:]
    @ObservationIgnored private var issuerFavorites: [String: UUID] = [:]
    @ObservationIgnored private var indexes: [UUID: TextSearch.Index] = [:]
    /// Laufender Aufbau der Suchindizes, damit er nicht doppelt läuft.
    @ObservationIgnored private var indexing: Task<Void, Never>?
    @ObservationIgnored private var isReconciling = false
    @ObservationIgnored private var isExporting = false
    /// Während des Ablegens kam Neues dazu.
    @ObservationIgnored private var exportsAgain = false
    @ObservationIgnored private var isReadingMissingText = false
    /// Der zuletzt geöffnete Editor. Sein Dokument wird nicht nachgelesen, sonst arbeitete er mit veralteten Seiten weiter.
    @ObservationIgnored weak var editor: ScanSession?
    @ObservationIgnored private var originalsExport: Task<Void, Never>?
    /// Laufende eigene Änderungen im Ordner; solange ruht der Abgleich, sonst entstünden doppelte Einträge.
    @ObservationIgnored private var writes = 0
    /// Laufendes Sichern verlassener Editoren je Dokument.
    @ObservationIgnored private var backgroundSaves: [UUID: Task<Void, Never>] = [:]
    private let settings: AppSettings

    private struct Stored: Codable {
        /// Fehlt bei Beständen, deren Seitentexte noch in dieser Datei stehen.
        var version: Int?
        var entries: [DocumentEntry], favorites: [Favorite], knownIssuers: [String: String], issuerFavorites: [String: UUID]
    }
    /// Frühere Fassung der Liste mit den Seitentexten.
    private struct OldTexts: Decodable {
        struct Entry: Decodable { var id: UUID; var pages: [String] }
        var entries: [Entry]
    }
    private static let file = URL.applicationSupportDirectory.appendingPathComponent("Library.json")

    init(settings: AppSettings) {
        self.settings = settings
        guard let data = try? Data(contentsOf: Self.file), let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        entries = stored.entries; favorites = stored.favorites; knownIssuers = stored.knownIssuers; issuerFavorites = stored.issuerFavorites
        // Einmalig: Seitentexte aus der Liste in eigene Dateien übernehmen.
        guard stored.version == nil, let old = try? JSONDecoder().decode(OldTexts.self, from: data) else { return }
        let texts = Dictionary(old.entries.map { ($0.id, $0.pages) }) { first, _ in first }
        for entry in entries { if let pages = texts[entry.id] { try? PageTexts.save(pages, for: entry) } }
        save()
    }

    private func save() {
        let stored = Stored(version: 2, entries: entries, favorites: favorites, knownIssuers: knownIssuers, issuerFavorites: issuerFavorites)
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(stored).write(to: Self.file, options: .atomic)
        } catch { problem = error.localizedDescription }
    }

    var issuers: DocumentReader.KnownIssuers { knownIssuers }
    func favorite(_ id: UUID?) -> Favorite? { favorites.first { $0.id == id } }

    // MARK: Sichern

    /// Legt ein PDF lokal ab und gibt es an iCloud Drive und den Favoriten weiter. Fehlschläge dort werden später nachgeholt.
    @discardableResult func store(_ pdf: Data, name: String, details: DocumentDetails, pages: [String], favoriteID: UUID?, replacing old: DocumentEntry? = nil, needsText: Bool, turnablePages: [Int]? = nil) async throws -> DocumentEntry {
        writes += 1
        defer { writes -= 1 }
        let clean = FileNaming.sanitized(name)
        let oldName = old.map { old in entries.first { $0.id == old.id }?.fileName ?? old.fileName }
        let fileName = try await Task.detached(priority: .userInitiated) { () -> String in
            guard let oldName else { return try FolderAccess.write(pdf, name: clean, to: FolderAccess.localFolder) }
            let current = try FolderAccess.write(pdf, name: clean, to: FolderAccess.localFolder, replacing: oldName)
            return try FolderAccess.rename(current, to: clean, in: FolderAccess.localFolder)
        }.value
        // Kopien und Originale können erst nach dem Öffnen des Dokuments abgelegt worden sein.
        var entry = entries.first { $0.id == old?.id } ?? old ?? DocumentEntry(fileName: fileName, date: details.date ?? .now, byteCount: pdf.count)
        if entry.favoriteID != favoriteID {
            entry.favoriteName = entry.formerCopies?.last { $0.favoriteID == favoriteID }?.fileName
            entry.formerCopies = entry.formerCopies?.filter { $0.favoriteID != favoriteID }
        }
        entry.fileName = fileName; entry.type = details.type; entry.issuer = details.issuer; entry.date = details.date ?? entry.date
        entry.textRevision = (entry.textRevision ?? 0) + 1; entry.byteCount = pdf.count; entry.favoriteID = favoriteID
        entry.needsCloudCopy = settings.copiesToCloud || entry.cloudName != nil
        entry.needsFavoriteCopy = favoriteID != nil
        entry.needsText = needsText ? true : nil; entry.turnablePages = needsText ? turnablePages : nil
        // Misslingt es, liest die Suche den Text aus dem PDF.
        try? PageTexts.save(pages, for: entry)
        put(entry)
        Task { await export() }
        return entry
    }

    /// Legt ein fremdes PDF unverändert zu den Dokumenten. Nil, wenn es nicht lesbar ist.
    func adopt(_ file: URL, name: String) async throws -> DocumentEntry? {
        writes += 1
        defer { writes -= 1 }
        let clean = FileNaming.sanitized(name)
        let fileName = try await Task.detached(priority: .userInitiated) { () -> String? in
            guard let document = PDFDocument(url: file), document.pageCount > 0 else { return nil }
            return try FolderAccess.write(Data(contentsOf: file), name: clean, to: FolderAccess.localFolder)
        }.value
        guard let fileName, var entry = await Self.examine(fileName, known: knownIssuers) else { return nil }
        entry.needsCloudCopy = settings.copiesToCloud
        put(entry)
        return entry
    }

    private func put(_ entry: DocumentEntry) {
        indexes[entry.id] = nil
        if let position = entries.firstIndex(where: { $0.id == entry.id }) { entries[position] = entry } else { entries.append(entry) }
        entries.sort { $0.date == $1.date ? $0.fileName > $1.fileName : $0.date > $1.date }
        save()
    }

    /// Bringt alle ausstehenden Kopien an ihr Ziel. Läuft nach dem Sichern und bei jedem Öffnen der App.
    func export() async {
        guard !isExporting else { exportsAgain = true; return }
        isExporting = true
        defer { isExporting = false }
        repeat { exportsAgain = false; await exportPending() } while exportsAgain
    }

    private func exportPending() async {
        var tried: Set<UUID> = []
        while let entry = entries.first(where: { ($0.needsCloudCopy || $0.needsFavoriteCopy || $0.formerCopies?.isEmpty == false) && !tried.contains($0.id) }) {
            tried.insert(entry.id)
            let favorite = entry.needsFavoriteCopy ? favorite(entry.favoriteID) : nil
            let result = await Task.detached(priority: .utility) { () -> (cloud: String?, favorite: (fileName: String, bookmark: Data?)?, error: Error?) in
                guard let data = try? Data(contentsOf: entry.url) else { return (nil, nil, nil) }
                let cloud = entry.needsCloudCopy ? FolderAccess.cloudFolder().flatMap { try? FolderAccess.write(data, name: entry.name, to: $0, replacing: entry.cloudName) } : nil
                guard let favorite else { return (cloud, nil, nil) }
                do { return (cloud, try FolderAccess.write(data, name: entry.name, to: favorite, replacing: entry.favoriteName), nil) } catch { return (cloud, nil, error) }
            }.value
            guard var current = entries.first(where: { $0.id == entry.id }) else { continue }
            // Wurde das Dokument inzwischen geändert, bleibt die Kopie vorgemerkt.
            let unchanged = current == entry
            if let cloud = result.cloud { current.cloudName = cloud; if unchanged { current.needsCloudCopy = false } }
            if let copy = result.favorite, current.favoriteID == entry.favoriteID {
                current.favoriteName = copy.fileName; if unchanged { current.needsFavoriteCopy = false }
                if let bookmark = copy.bookmark, let position = favorites.firstIndex(where: { $0.id == entry.favoriteID }) { favorites[position].bookmark = bookmark }
            }
            if entry.needsFavoriteCopy, favorite == nil { current.needsFavoriteCopy = false }
            if let favorite, result.error != nil { problem = String(localized: "„\(entry.name)“ konnte nicht in „\(favorite.name)“ abgelegt werden. Es wird beim nächsten Öffnen erneut versucht.") }
            if !unchanged { tried.remove(entry.id) }
            if current != entries.first(where: { $0.id == entry.id }) { put(current) }
            let isPlaced = current.favoriteID == nil ? !current.needsCloudCopy || !settings.usesCloud : current.favoriteName != nil && !current.needsFavoriteCopy
            if unchanged, isPlaced, current.formerCopies?.isEmpty == false { await removeFormerCopies(of: current) }
        }
    }

    /// Räumt nach dem Verschieben den alten Ordner auf. Fehlschläge bleiben vorgemerkt.
    private func removeFormerCopies(of entry: DocumentEntry) async {
        for copy in entry.formerCopies ?? [] {
            var isDone = true
            if let folder = favorite(copy.favoriteID) {
                do {
                    let removed = try await Task.detached(priority: .utility) { try FolderAccess.delete(copy.fileName, in: folder, ifEqualTo: Data(contentsOf: entry.url)) }.value
                    if !removed { problem = String(localized: "„\(entry.name)“ wurde in „\(folder.name)“ geändert und bleibt dort zusätzlich liegen.") }
                } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {} catch { problem = error.localizedDescription; isDone = false }
            }
            guard isDone, var current = entries.first(where: { $0.id == entry.id }) else { continue }
            current.formerCopies = current.formerCopies?.filter { $0 != copy }
            if current.formerCopies?.isEmpty == true { current.formerCopies = nil }
            put(current)
        }
    }

    /// Verschiebt Dokumente in einen Favoriten oder ohne `favoriteID` in den eigenen Ordner. Die alte Kopie bleibt, bis das Dokument am neuen Ort liegt.
    func move(_ ids: Set<UUID>, to favoriteID: UUID?) async {
        for id in ids { await backgroundSaves[id]?.value }
        for index in entries.indices where ids.contains(entries[index].id) && entries[index].favoriteID != favoriteID {
            var entry = entries[index], former = entry.formerCopies ?? []
            if let old = entry.favoriteID, let name = entry.favoriteName { former.append(FavoriteCopy(favoriteID: old, fileName: name)) }
            // Geht es zurück, bevor aufgeräumt ist, wird die alte Kopie wieder die gültige.
            entry.favoriteName = former.last { $0.favoriteID == favoriteID }?.fileName
            former.removeAll { $0.favoriteID == favoriteID }
            entry.favoriteID = favoriteID; entry.needsFavoriteCopy = favoriteID != nil
            entry.formerCopies = former.isEmpty ? nil : former
            if settings.copiesToCloud, favoriteID == nil || entry.cloudName == nil { entry.needsCloudCopy = true }
            entries[index] = entry
        }
        save()
        await export()
    }

    // MARK: Fehlender Text

    /// Liest Dokumente nach, deren Texterkennung beim Sichern gescheitert ist. Läuft bei jedem Öffnen der App; Fehlschläge bleiben vorgemerkt.
    func readMissingText() async {
        guard !isReadingMissingText else { return }
        isReadingMissingText = true
        defer { isReadingMissingText = false }
        let compression = settings.compression
        for entry in entries where entry.needsText == true && !isOpen(entry.id) {
            guard let found = await Task.detached(priority: .utility, operation: { await Self.readAgain(entry, compression) }).value else { continue }
            saveInBackground(entry.id) { [self] in
                // Inzwischen bearbeitete oder gelöschte Dokumente bleiben, wie sie sind.
                guard let current = entries.first(where: { $0.id == entry.id }), current.needsText == true, current.textRevision == entry.textRevision, !isOpen(entry.id) else { return }
                await add(found, to: current)
            }
            await backgroundSaves[entry.id]?.value
        }
    }

    private func isOpen(_ id: UUID) -> Bool { editor.map { $0.entry?.id == id && !$0.isClosed } ?? false }

    /// `pdf` ist nil bei fremden Dokumenten: Sie bleiben unverändert, nur die Suche bekommt den Text. `turns` sind die Vierteldrehungen je Seite.
    private typealias FoundText = (pdf: Data?, pages: [String], first: [TextLine], turns: [Int])

    nonisolated private static func readAgain(_ entry: DocumentEntry, _ compression: Compression) async -> FoundText? {
        guard let document = PDFDocument(url: entry.url), document.pageCount > 0 else { return nil }
        let images = (0..<document.pageCount).compactMap { document.page(at: $0).flatMap(PDFImages.storedJPEG) }
        guard images.count == document.pageCount else {
            let found = await texts(of: document)
            return found.isComplete ? (nil, found.pages, found.first, []) : nil
        }
        var pages: [FinishedPage] = [], allTurns: [Int] = []
        for (number, jpeg) in images.enumerated() {
            guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
            let (page, turns, reading) = entry.turnablePages?.contains(number) == true ? await TextReader.readUpright(image) : (image, 0, await TextReader.read(image))
            guard reading.isComplete else { return nil }
            allTurns.append(turns)
            // Aufrechte Seiten behalten ihr Bild; nur gedrehte werden neu komprimiert, graue bleiben dabei grau.
            guard turns != 0 else { pages.append(FinishedPage(jpeg: jpeg, pixelWidth: image.width, pixelHeight: image.height, lines: reading.lines)); continue }
            guard let turned = PageProcessor.finish(page, color: image.colorSpace?.model == .monochrome ? .blackWhite : .color, compression: compression, lines: reading.lines) else { return nil }
            pages.append(turned)
        }
        guard let pdf = PDFWriter.pdf(pages, title: entry.name) else { return nil }
        return (pdf, pages.map { $0.lines.map(\.text).joined(separator: "\n") }, pages[0].lines, allTurns)
    }

    /// Ergänzt Text und fehlende Angaben. Was schon eingetragen ist, bleibt; ein selbst gewählter Name auch.
    private func add(_ found: FoundText, to entry: DocumentEntry) async {
        let details = DocumentReader.rules(found.first, known: knownIssuers)
        // Ohne jeden Text war das Datum nur der Tag des Sicherns.
        let hadText = await Task.detached { PageTexts.load(entry).contains { !$0.isEmpty } }.value
        let type = entry.type ?? details.type, issuer = entry.issuer ?? (details.issuerIsSure ? details.issuer : nil), date = hadText ? entry.date : details.date ?? entry.date
        guard let pdf = found.pdf else {
            var entry = entry
            (entry.type, entry.issuer, entry.date, entry.needsText) = (type, issuer, date, nil)
            entry.turnablePages = nil
            entry.textRevision = (entry.textRevision ?? 0) + 1
            try? PageTexts.save(found.pages, for: entry)
            put(entry)
            return
        }
        let name = entry.name == FileNaming.name(date: entry.date, type: entry.type, issuer: entry.issuer) ? FileNaming.name(date: date, type: type, issuer: issuer) : entry.name
        // Misslingt das Schreiben, bleibt das Dokument vorgemerkt.
        guard let saved = try? await store(pdf, name: name, details: DocumentDetails(type: type, issuer: issuer, date: date), pages: found.pages, favoriteID: entry.favoriteID, replacing: entry, needsText: false) else { return }
        await updateOriginals(of: saved, scan: pdf, pages: found.turns.enumerated().map { ($0.offset, PageRecipe(turns: $0.element, isFinished: true)) })
    }

    // MARK: Originale

    /// Legt vorgemerkte Originalfotos ab. Läuft nach dem Sichern und bei jedem Öffnen der App; Fehlschläge bleiben vorgemerkt.
    func exportOriginals() async {
        // Nacheinander, damit kein Ordner doppelt bearbeitet wird.
        let previous = originalsExport
        let task = Task { await previous?.value; await placeOriginals() }
        originalsExport = task
        await task.value
    }

    private func placeOriginals() async {
        for id in await Task.detached(operation: { Originals.staged() }).value {
            guard let entry = entries.first(where: { $0.id == id }) else { await Task.detached { Originals.discard(id) }.value; continue }
            let name = entry.name, usesCloud = settings.usesCloud
            guard let place = await Task.detached(priority: .utility, operation: { try? Originals.place(id, name: name, usesCloud: usesCloud) }).value else { continue }
            guard var current = entries.first(where: { $0.id == id }) else { await Task.detached { try? Originals.delete(place) }.value; continue }
            current.originals = place
            put(current)
            if current.name != name { await renameOriginals(of: id) }
        }
    }

    /// Hält die Zuordnung nach dem Bearbeiten eines gesicherten Dokuments aktuell.
    func updateOriginals(of entry: DocumentEntry, scan pdf: Data, pages: [(number: Int?, edit: PageRecipe)]) async {
        await exportOriginals()
        guard let place = entries.first(where: { $0.id == entry.id })?.originals else { return }
        do { try await Task.detached { try Originals.update(place, scan: Originals.checksum(pdf), pages: pages) }.value } catch { problem = error.localizedDescription }
        await renameOriginals(of: entry.id)
    }

    private func renameOriginals(of id: UUID) async {
        guard let entry = entries.first(where: { $0.id == id }), let place = entry.originals, place.folder != entry.name else { return }
        let name = entry.name
        guard let renamed = await Task.detached(operation: { try? Originals.rename(place, to: name) }).value,
              var current = entries.first(where: { $0.id == id }) else { return }
        current.originals = renamed
        put(current)
    }

    // MARK: Ändern

    func backgroundSave(_ id: UUID) -> Task<Void, Never>? { backgroundSaves[id] }

    /// Läuft auch zu Ende, wenn die App gleich danach in den Hintergrund geht.
    func saveInBackground(_ id: UUID, _ work: @escaping @MainActor () async -> Void) {
        let previous = backgroundSaves[id]
        var token = UIBackgroundTaskIdentifier.invalid
        let end = { @MainActor in
            guard token != .invalid else { return }
            UIApplication.shared.endBackgroundTask(token); token = .invalid
        }
        token = UIApplication.shared.beginBackgroundTask { MainActor.assumeIsolated { end() } }
        let task = Task {
            await previous?.value
            await work()
            end()
        }
        backgroundSaves[id] = task
        Task { await task.value; if backgroundSaves[id] == task { backgroundSaves[id] = nil } }
    }

    /// Neuer Name, Typ, Aussteller oder Ordner; die Seiten bleiben unangetastet.
    func updateDetails(of entry: DocumentEntry, name: String, details: DocumentDetails, favoriteID: UUID?) async {
        let entry = entries.first { $0.id == entry.id } ?? entry, url = entry.url
        do {
            let (pdf, pages) = try await Task.detached { (try Data(contentsOf: url), PageTexts.load(entry)) }.value
            try await store(pdf, name: name, details: details, pages: pages, favoriteID: favoriteID, replacing: entry, needsText: entry.needsText == true, turnablePages: entry.turnablePages)
            await renameOriginals(of: entry.id)
            // Auch eine spätere Berichtigung gilt für die nächsten Belege.
            if let issuer = details.issuer?.nonEmpty, issuer != entry.issuer {
                let lines = await Task.detached { await Self.firstPage(pdf) }.value
                learn(issuer: issuer, from: lines, favoriteID: nil, favoriteWasChosen: false)
                save()
            }
        } catch { problem = error.localizedDescription }
    }

    func rename(_ entry: DocumentEntry, to name: String) async {
        await backgroundSaves[entry.id]?.value
        let entry = entries.first { $0.id == entry.id } ?? entry
        writes += 1
        defer { writes -= 1 }
        let clean = FileNaming.sanitized(name)
        do {
            let result = try await Task.detached { () -> (String, String?) in
                let local = try FolderAccess.rename(entry.fileName, to: clean, in: FolderAccess.localFolder)
                let cloud = entry.cloudName.flatMap { old in FolderAccess.cloudFolder().flatMap { try? FolderAccess.rename(old, to: clean, in: $0) } }
                return (local, cloud)
            }.value
            guard var current = entries.first(where: { $0.id == entry.id }) else { return }
            current.fileName = result.0; current.cloudName = result.1 ?? current.cloudName
            put(current)
            await renameOriginals(of: entry.id)
        } catch { problem = error.localizedDescription }
    }

    /// Löscht das Dokument samt Originalen in der App und im eigenen iCloud-Ordner. Kopien in Favoriten bleiben liegen.
    func delete(_ entry: DocumentEntry) async {
        await backgroundSaves[entry.id]?.value
        writes += 1
        defer { writes -= 1 }
        // Die Liste kann einen älteren Stand übergeben.
        let entry = entries.first { $0.id == entry.id } ?? entry, originals = entry.originals
        do {
            try await Task.detached {
                try FolderAccess.delete(entry.fileName, in: FolderAccess.localFolder)
                if let cloud = entry.cloudName, let folder = FolderAccess.cloudFolder() { try FolderAccess.delete(cloud, in: folder) }
                if let place = originals { try Originals.delete(place) }
                Originals.discard(entry.id)
                PageTexts.delete(entry.id)
            }.value
            entries.removeAll { $0.id == entry.id }
            indexes[entry.id] = nil
            save()
        } catch { problem = error.localizedDescription }
    }

    // MARK: Favoriten

    func addFavorite(_ folder: URL) -> Favorite? {
        guard let favorite = Favorite(folder: folder) else { problem = String(localized: "Der Ordner ist nicht erreichbar."); return nil }
        favorites.append(favorite); save()
        return favorite
    }

    func update(_ favorite: Favorite) {
        guard let position = favorites.firstIndex(where: { $0.id == favorite.id }), favorites[position] != favorite else { return }
        favorites[position] = favorite; save()
    }

    func removeFavorites(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) { favorites.remove(at: index) }
        issuerFavorites = issuerFavorites.filter { pair in favorites.contains { $0.id == pair.value } }
        save()
    }

    /// Ziel nach Typ und Aussteller: zuerst was der Nutzer für diesen Aussteller zuletzt gewählt hat, dann die genaueste Regel.
    func suggestedFavorite(for details: DocumentDetails) -> UUID? {
        if let issuer = details.issuer?.lowercased(), let id = issuerFavorites[issuer], favorite(id) != nil { return id }
        return favorites.filter { $0.matches(details) }.max { ($0.issuer?.nonEmpty == nil ? 0 : 1) < ($1.issuer?.nonEmpty == nil ? 0 : 1) }?.id
    }

    /// Merkt sich bestätigte Aussteller und von Hand gewählte Ziele für das nächste Mal.
    func learn(issuer: String?, from lines: [TextLine], favoriteID: UUID?, favoriteWasChosen: Bool) {
        guard let issuer = issuer?.nonEmpty else { return }
        DocumentReader.learn(issuer, from: lines, into: &knownIssuers)
        if favoriteWasChosen { issuerFavorites[issuer.lowercased()] = favoriteID }
    }

    // MARK: Suche

    func search(_ query: String) async -> [SearchResult] {
        let words = TextSearch.words(query)
        guard !words.isEmpty else { return entries.map { SearchResult(entry: $0) } }
        await buildIndexes()
        let all = entries, known = indexes
        return await TextSearch.parallel(all) { entry -> SearchResult? in
            let index = known[entry.id] ?? Self.index(entry)
            return TextSearch.matches(index, words) ? SearchResult(entry: entry, hit: TextSearch.hit(words, pages: index.pages)) : nil
        }.compactMap { $0 }
    }

    /// Baut fehlende Suchindizes. Läuft schon beim Öffnen der Bibliothek, damit die erste Suche nicht darauf wartet.
    func buildIndexes() async {
        await indexing?.value
        let missing = entries.filter { indexes[$0.id] == nil }
        guard !missing.isEmpty else { return }
        let task = Task { await buildIndexes(missing) }
        indexing = task
        await task.value
        if indexing == task { indexing = nil }
    }

    private func buildIndexes(_ missing: [DocumentEntry]) async {
        let built = await TextSearch.parallel(missing) { (entry: $0, index: Self.index($0)) }
        // Inzwischen geänderte Dokumente bekommen beim nächsten Mal einen neuen Index.
        let current = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        for (entry, index) in built where current[entry.id] == entry { indexes[entry.id] = index }
    }

    nonisolated private static func index(_ entry: DocumentEntry) -> TextSearch.Index {
        TextSearch.index(name: entry.name + " " + entry.title, pages: PageTexts.load(entry))
    }

    // MARK: Abgleich mit „Dateien“

    /// Übernimmt PDFs, die in „Dateien“ dazugekommen sind, und vergisst dort gelöschte.
    func reconcile() async {
        guard !isReconciling, writes == 0 else { return }
        isReconciling = true
        defer { isReconciling = false }
        let before = entries
        let names = await Task.detached { (try? FileManager.default.contentsOfDirectory(atPath: FolderAccess.localFolder.path))?.filter { $0.lowercased().hasSuffix(".pdf") } }.value.map(Set.init)
        guard let names, writes == 0, entries == before else { return }
        let missing = before.filter { !names.contains($0.fileName) }
        if !missing.isEmpty { let ids = Set(missing.map(\.id)); entries.removeAll { ids.contains($0.id) }; ids.forEach(PageTexts.delete); save() }
        for name in names.subtracting(entries.map(\.fileName)) {
            guard let found = await Self.examine(name, known: knownIssuers) else { continue }
            guard writes == 0 else { return }
            if !entries.contains(where: { $0.fileName == name }) { put(found) }
        }
    }

    /// Der Text der ersten Seite mit seiner Lage.
    nonisolated private static func firstPage(_ pdf: Data) async -> [TextLine] {
        guard let page = PDFDocument(data: pdf)?.page(at: 0), let image = PDFImages.image(of: page, maxDimension: 2000) else { return [] }
        return await TextReader.read(image).lines
    }

    nonisolated private static func examine(_ fileName: String, known: DocumentReader.KnownIssuers) async -> DocumentEntry? {
        let url = FolderAccess.localFolder.appendingPathComponent(fileName)
        guard let document = PDFDocument(url: url), document.pageCount > 0 else { return nil }
        let (pages, first, isComplete) = await texts(of: document)
        let details = DocumentReader.rules(first, known: known), values = try? url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
        let entry = DocumentEntry(fileName: fileName, type: details.type, issuer: details.issuerIsSure ? details.issuer : nil, date: details.date ?? values?.creationDate ?? .now,
                                  byteCount: values?.fileSize ?? 0, needsText: isComplete ? nil : true)
        try? PageTexts.save(pages, for: entry)
        return entry
    }

    /// Text je Seite aus dem PDF, für Seiten ohne Text aus der Texterkennung; dazu die Zeilen der ersten Seite mit ihrer Lage.
    nonisolated private static func texts(of document: PDFDocument) async -> (pages: [String], first: [TextLine], isComplete: Bool) {
        var pages: [String] = [], first: [TextLine] = [], isComplete = true
        for number in 0..<document.pageCount {
            guard let page = document.page(at: number) else { continue }
            var text = page.string ?? ""
            if number == 0 || text.count < 10, let image = PDFImages.image(of: page, maxDimension: 2000) {
                let reading = await TextReader.read(image), lines = reading.lines
                if !reading.isComplete { isComplete = false }
                if number == 0 { first = lines }
                if text.count < 10 { text = lines.map(\.text).joined(separator: "\n") }
            }
            pages.append(text)
        }
        return (pages, first, isComplete)
    }
}

enum PDFImages {
    /// Das eingebettete Bild einer von der App geschriebenen Seite, unverändert. Fehlt, wenn die Seite anders aufgebaut ist.
    static func storedJPEG(of page: PDFPage) -> Data? {
        guard page.rotation == 0, page.annotations.isEmpty, page.document?.documentAttributes?[PDFDocumentAttribute.creatorAttribute] as? String == PDFWriter.creator,
              let dictionary = page.pageRef?.dictionary else { return nil }
        var resources: CGPDFDictionaryRef?, objects: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources,
              CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects, CGPDFDictionaryGetCount(objects) == 1 else { return nil }
        var found: Data?
        CGPDFDictionaryApplyBlock(objects, { _, object, _ in
            var stream: CGPDFStreamRef?, format = CGPDFDataFormat.raw
            if CGPDFObjectGetValue(object, .stream, &stream), let stream, let data = CGPDFStreamCopyData(stream, &format), format == .jpegEncoded { found = data as Data }
            return true
        }, nil)
        return found
    }

    /// Zeichnet eine PDF-Seite als Bild, zum Bearbeiten und für die Texterkennung.
    static func image(of page: PDFPage, maxDimension: CGFloat) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox), turned = page.rotation % 180 != 0
        let size = turned ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = maxDimension / max(size.width, size.height)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: size.width * scale, height: size.height * scale), format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: CGSize(width: size.width * scale, height: size.height * scale)))
            context.cgContext.translateBy(x: 0, y: size.height * scale); context.cgContext.scaleBy(x: scale, y: -scale)
            page.draw(with: .mediaBox, to: context.cgContext)
        }.cgImage
    }
}

/// Kleine Vorschaubilder für die Liste.
@MainActor enum Thumbnails {
    private static let cache = NSCache<NSString, UIImage>()

    static func cached(_ entry: DocumentEntry) -> UIImage? { cache.object(forKey: key(entry)) }

    static func load(_ entry: DocumentEntry) async -> UIImage? {
        if let image = cached(entry) { return image }
        let url = entry.url
        guard let image = await Task.detached(priority: .utility, operation: { PDFDocument(url: url)?.page(at: 0).flatMap { PDFImages.image(of: $0, maxDimension: 320) } }).value else { return nil }
        let result = UIImage(cgImage: image)
        cache.setObject(result, forKey: key(entry))
        return result
    }

    private static func key(_ entry: DocumentEntry) -> NSString { "\(entry.id)-\(entry.byteCount)" as NSString }
}
