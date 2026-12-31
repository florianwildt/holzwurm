import CoreTransferable
import Observation
import PDFKit
import UIKit

/// Eine aufgenommene Seite. Das Originalfoto liegt bis zum Sichern in der App und wandert dann auf Wunsch zu den Originalen.
@MainActor @Observable final class ScanPage: Identifiable {
    let id: UUID
    let original: URL
    var recipe: PageRecipe
    /// Von Hand gesetzte Ecken und Drehungen ändert die App nicht mehr.
    var cornersAreManual: Bool
    var turnsAreManual: Bool
    /// Das Original ist das Bild aus dem gesicherten PDF. Bleibt die Seite unverändert, wird es nicht neu komprimiert.
    var isStored = false
    /// Seitenzahl im gesicherten PDF, wenn die Seite von dort stammt.
    var storedNumber: Int?
    /// Automatisch erkannte Ecken; bleiben beim Verschieben von Hand erhalten.
    @ObservationIgnored var detected: Quad?
    /// Wie es zur Aufnahme kam; nil bei importierten Fotos.
    @ObservationIgnored var capture: CaptureReport?
    var cornersAreChecked = false
    var preview: UIImage?
    var isUnreadable = false
    @ObservationIgnored var finished: FinishedPage?
    var finishedKey: Key?
    /// Das fertige Foto ist für die Wiedererkennung gelesen.
    @ObservationIgnored fileprivate var isLearned = false
    /// Fehlgeschlagene Texterkennungen in Folge; 0, sobald die Seite vollständig gelesen ist, auch wenn sie leer ist.
    var failedReads = 0
    @ObservationIgnored fileprivate var nextRead = Date.distantPast
    /// Fundstellen der Suche und die Fassung der Seite, zu der sie gehören.
    fileprivate var found: (recipe: PageRecipe, matches: [TextMatches.Match])?
    /// Nach einer Änderung gelten die Fundstellen erst wieder, wenn die Seite neu gelesen ist.
    var matches: [TextMatches.Match] { found.map { $0.recipe == recipe ? $0.matches : [] } ?? [] }

    struct Key: Equatable { var recipe: PageRecipe; var compression: Compression }

    init(id: UUID = UUID(), original: URL, recipe: PageRecipe, isManual: Bool = false) {
        self.id = id; self.original = original; self.recipe = recipe
        cornersAreManual = isManual; turnsAreManual = isManual
    }

    /// Nach drei Wiederholungen gilt die Seite auch ohne Text als fertig, damit das Sichern nicht hängt. `Library` liest sie später nach.
    func needsWork(_ compression: Compression) -> Bool {
        !isUnreadable && (preview == nil || !(cornersAreChecked || cornersAreManual) || finishedKey != Key(recipe: recipe, compression: compression) || (1...3).contains(failedReads))
    }

    /// Eine Seite, der nur noch der Text fehlt, wartet vor dem nächsten Versuch kurz.
    fileprivate func isDue(_ compression: Compression) -> Bool {
        needsWork(compression) && (finishedKey != Key(recipe: recipe, compression: compression) || nextRead <= .now)
    }
}

/// Der laufende Scan: sammelt Seiten, optimiert sie im Hintergrund, liest Text und schlägt Name und Ziel vor.
@MainActor @Observable final class ScanSession {
    private(set) var pages: [ScanPage] = []
    /// Seiten aus einem früheren Start, über die der Nutzer noch nicht entschieden hat.
    private(set) var restored: Set<UUID> = []
    var currentID: UUID?
    /// Wörter, nach denen in der Bibliothek gesucht wurde; ihre Fundstellen sind auf den Seiten markiert.
    private(set) var searchWords: [String] = []
    private(set) var currentMatch: MatchID?
    private(set) var details = DocumentDetails()
    private(set) var detailsAreReady = false
    private(set) var isSaving = false
    /// Sichert einen neuen Scan, dessen Prüfung verlassen wurde. Solange nimmt die Kamera nichts Neues auf.
    private(set) var leaving: Task<Void, Never>?
    var favoriteID: UUID?
    var name = ""
    var problem: String?
    /// Gesetzt, wenn ein bereits gesichertes Dokument bearbeitet wird.
    @ObservationIgnored private(set) var entry: DocumentEntry?

    /// Seiten beim Öffnen des gesicherten Dokuments; nil, solange sie laden.
    @ObservationIgnored private var loadedPages: [PageState]?
    /// Gesichert, verworfen oder verlassen: Danach wird nichts mehr automatisch gesichert.
    @ObservationIgnored private(set) var isClosed = false
    @ObservationIgnored private var customName = false
    @ObservationIgnored private var customType = false
    @ObservationIgnored private var customIssuer = false
    @ObservationIgnored private var customFavorite = false
    /// Zuletzt ausgewerteter Text, damit weitere Seiten keine neue Auswertung auslösen.
    @ObservationIgnored private var readLines: [TextLine]?
    @ObservationIgnored private var readResult = DocumentDetails()
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private let folder: URL
    let settings: AppSettings
    let library: Library
    /// Blätter dieses Scans, damit die Automatik keines doppelt aufnimmt.
    @ObservationIgnored let sheets = SheetMemory()

    struct MatchID: Equatable { var page: UUID; var index: Int }
    private struct PageState: Equatable { var id: UUID; var recipe: PageRecipe }
    private struct Record: Codable { var id: UUID; var recipe: PageRecipe; var cornersAreManual, turnsAreManual: Bool; var detected: Quad?; var capture: CaptureReport? }

    init(settings: AppSettings, library: Library, editing entry: DocumentEntry? = nil, page: Int = 1) {
        self.settings = settings; self.library = library; self.entry = entry
        folder = entry == nil ? URL.applicationSupportDirectory.appendingPathComponent("Scan", isDirectory: true)
            : FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if entry == nil { restore() } else { library.editor = self; loadEntry(page) }
    }

    /// Der Editor kann jederzeit über „Zurück“ verlassen werden; die Arbeitskopien gehen mit ihm.
    deinit { if entry != nil { try? FileManager.default.removeItem(at: folder) } }

    var isReady: Bool { !pages.isEmpty && detailsAreReady && !pages.contains { $0.needsWork(settings.compression) } }
    var byteCount: Int? { isReady ? pages.reduce(0) { $0 + ($1.finished?.jpeg.count ?? 0) } : nil }
    var finishedCount: Int { pages.count { !$0.needsWork(settings.compression) } }
    var currentIndex: Int { pages.firstIndex { $0.id == currentID } ?? 0 }

    // MARK: Seiten

    func add(_ data: Data, report: CaptureReport? = nil, print: SheetPrint? = nil) {
        let id = UUID(), url = folder.appendingPathComponent("\(id.uuidString).jpg")
        do { try data.write(to: url, options: .atomic) } catch { problem = error.localizedDescription; return }
        append(id, url, report)
        currentID = id
        let ids = Set(pages.map(\.id)), sheets = sheets
        Task { await sheets.setPages(ids); if let print { await sheets.learn(print, for: id) } }
    }

    /// Liest die Seiten, die die Kamera noch nicht wiedererkennt. Läuft nur, solange die Kamera offen ist.
    func learnSheets() async {
        await sheets.setPages(Set(pages.map(\.id)))
        while !Task.isCancelled, let page = pages.first(where: { !$0.isLearned && $0.preview != nil && !$0.isUnreadable }) {
            let url = page.original, quad = page.recipe.quad
            let print = await Self.sheetPrint(url, quad)
            page.isLearned = true
            if let print { await sheets.learn(print, for: page.id) }
        }
    }

    /// Seiten, deren Ecken feststehen; ändert sich die Zahl, gibt es Neues zu lesen.
    var learnableCount: Int { pages.count { $0.preview != nil } }

    @concurrent nonisolated private static func sheetPrint(_ url: URL, _ quad: Quad) async -> SheetPrint? {
        guard let image = ImageTools.load(url, maxDimension: 1600) else { return nil }
        return await SheetPrint.read(image, quad)
    }

    /// Fügt vorhandene Fotos in ihrer Reihenfolge an und zeigt das erste davon.
    func add(_ photos: [Data]) {
        let first = pages.count
        for photo in photos { add(photo) }
        if pages.indices.contains(first) { currentID = pages[first].id }
    }

    /// Übernimmt eine Bilddatei, ohne sie zu kopieren.
    func add(moving file: URL) -> UUID? {
        let id = UUID(), url = folder.appendingPathComponent("\(id.uuidString).jpg")
        do { try FileManager.default.moveItem(at: file, to: url) } catch { problem = error.localizedDescription; return nil }
        append(id, url)
        return id
    }

    private func append(_ id: UUID, _ url: URL, _ report: CaptureReport? = nil) {
        let page = ScanPage(id: id, original: url, recipe: PageRecipe(color: settings.color, fillsCorners: settings.fillsCorners))
        page.capture = report
        pages.append(page)
        changed()
    }

    func remove(_ ids: Set<UUID>) {
        let position = currentIndex
        for page in pages where ids.contains(page.id) { try? FileManager.default.removeItem(at: page.original) }
        pages.removeAll { ids.contains($0.id) }
        if !pages.contains(where: { $0.id == currentID }) { currentID = pages.isEmpty ? nil : pages[min(position, pages.count - 1)].id }
        guard pages.isEmpty else { changed(); return }
        reset()
        // Mit der letzten Seite geht auch das gesicherte Dokument.
        if let entry { close(); Task { await library.delete(entry) } }
    }

    /// Ob mit diesen Seiten das gesicherte Dokument selbst gelöscht wird.
    func deletesDocument(_ ids: Set<UUID>) -> Bool { entry != nil && !pages.isEmpty && ids.isSuperset(of: pages.map(\.id)) }

    func rotate(_ ids: Set<UUID>, by turns: Int) {
        for page in pages where ids.contains(page.id) {
            page.recipe.turns = (page.recipe.turns + turns + 4) % 4
            page.turnsAreManual = true
            // Sofort sichtbar; die endgültige Fassung folgt im Hintergrund.
            if let image = page.preview?.cgImage { page.preview = UIImage(cgImage: ImageTools.rotated(image, quarterTurns: turns)) }
        }
        changed()
    }

    func setColor(_ ids: Set<UUID>, _ color: PageColor) {
        for page in pages where ids.contains(page.id) && page.recipe.color != color {
            page.recipe.color = color
            // Schwarz-Weiß ist sofort sichtbar; Farbe kommt aus dem Original im Hintergrund zurück.
            if color == .blackWhite, let image = page.preview?.cgImage { page.preview = UIImage(cgImage: ImageTools.grayscale(image)) }
        }
        changed()
    }

    func setCrop(_ page: ScanPage, quad: Quad?, turns: Int, color: PageColor) {
        if let quad { page.recipe.quad = quad; page.cornersAreManual = true }
        if page.recipe.turns != turns { page.recipe.turns = turns; page.turnsAreManual = true }
        page.recipe.color = color
        changed()
    }

    func reset() {
        worker?.cancel(); worker = nil
        for page in pages { try? FileManager.default.removeItem(at: page.original) }
        pages = []; currentID = nil
        resetDetails()
        persist()
    }

    private func resetDetails() {
        details = DocumentDetails(); detailsAreReady = false
        name = ""; favoriteID = nil; readLines = nil
        customName = false; customType = false; customIssuer = false; customFavorite = false
    }

    /// Entfernt die Arbeitskopien eines bearbeiteten Dokuments.
    func close() {
        isClosed = true
        worker?.cancel()
        if entry != nil { try? FileManager.default.removeItem(at: folder) }
    }

    private func changed() { detailsAreReady = false; persist(); work() }

    // MARK: Fundstellen

    var matches: [MatchID] { pages.flatMap { page in page.matches.indices.map { MatchID(page: page.id, index: $0) } } }
    var matchNumber: Int? { matches.firstIndex { $0 == currentMatch }.map { $0 + 1 } }

    func search(_ words: [String]) {
        guard words != searchWords else { return }
        searchWords = words
        currentMatch = nil
        for page in pages { page.found = nil; findMatches(on: page) }
        readStoredMatches()
    }

    /// Liest die Fundstellen aus dem unsichtbaren Text des gesicherten PDFs, damit sie nicht auf die Texterkennung warten.
    private func readStoredMatches() {
        guard let entry, let loadedPages, !searchWords.isEmpty else { return }
        let words = searchWords, url = entry.url
        Task {
            let stored = await Task.detached(priority: .userInitiated) { TextMatches.find(words, in: url) }.value
            guard words == searchWords, !isClosed else { return }
            for page in pages where page.found == nil {
                guard let number = page.storedNumber, let matches = stored[number], let recipe = loadedPages.first(where: { $0.id == page.id })?.recipe else { continue }
                page.found = (recipe, matches)
            }
            selectFirstMatch()
        }
    }

    /// Springt zur nächsten oder vorigen Fundstelle, ausgehend von der gezeigten Seite.
    func showMatch(forward: Bool) {
        let all = matches, order = pages.map(\.id)
        guard !all.isEmpty else { return }
        let match: MatchID
        if let current = currentMatch, current.page == currentID, let position = all.firstIndex(of: current) {
            match = all[(position + (forward ? 1 : all.count - 1)) % all.count]
        } else {
            let shown = currentIndex
            func position(_ match: MatchID) -> Int { order.firstIndex(of: match.page) ?? 0 }
            match = forward ? all.first { position($0) >= shown } ?? all[0] : all.last { position($0) <= shown } ?? all[all.count - 1]
        }
        currentMatch = match
        currentID = match.page
    }

    private func findMatches(on page: ScanPage) {
        guard !searchWords.isEmpty, let finished = page.finished, page.finishedKey?.recipe == page.recipe else { return }
        let matches = TextMatches.find(searchWords, in: finished.lines)
        // Die Texterkennung schärft nur die Lage nach; Zahl und Auswahl der Treffer sollen dabei nicht springen.
        if !page.matches.isEmpty, page.matches.count != matches.count { return }
        page.found = (page.recipe, matches)
        selectFirstMatch()
    }

    private func selectFirstMatch() {
        // Die Suche öffnet die Seite mit dem ersten Treffer; dort beginnt auch die Zählung.
        if matchNumber == nil { currentMatch = matches.first { $0.page == currentID } ?? matches.first }
    }

    // MARK: Hintergrundarbeit

    func work() {
        guard worker == nil else { return }
        worker = Task {
            while !Task.isCancelled {
                let compression = settings.compression
                // Zuerst bekommt jede Seite schnell ein Bild, danach folgt die gründliche Fassung.
                // Nach einer Suche geht die gezeigte Seite vor, damit ihre Treffer gleich markiert sind.
                let shown = searchWords.isEmpty ? nil : pages.first { $0.id == currentID && $0.isDue(compression) }
                guard let page = shown ?? pages.first(where: { $0.preview == nil && !$0.isUnreadable }) ?? pages.first(where: { $0.isDue(compression) }) else {
                    guard pages.contains(where: { $0.needsWork(compression) }) else { break }
                    try? await Task.sleep(for: .milliseconds(250))
                    continue
                }
                if page.preview == nil { await prepare(page) } else { await optimize(page, compression) }
            }
            guard !Task.isCancelled else { return }
            if !pages.isEmpty { await readDetails() }
            guard !Task.isCancelled else { return }
            worker = nil
            if pages.contains(where: { $0.needsWork(settings.compression) }) || (!pages.isEmpty && !detailsAreReady) { work() }
        }
    }

    private func prepare(_ page: ScanPage) async {
        let url = page.original, recipe = page.recipe, manual = page.cornersAreManual
        let result = await Self.quickLook(url, recipe, detects: !manual)
        guard let result else { page.isUnreadable = true; problem = String(localized: "Eine Seite ist nicht lesbar und wird nicht mitgesichert."); return }
        if !page.cornersAreManual, page.recipe == recipe { page.recipe = result.recipe; page.detected = result.recipe.quad }
        page.preview = result.preview
    }

    private func optimize(_ page: ScanPage, _ compression: Compression) async {
        let url = page.original, recipe = page.recipe
        let detects = !page.cornersAreManual && !page.cornersAreChecked, turns = !page.turnsAreManual
        guard let result = await Self.fullPass(url, recipe, compression, detects: detects, turns: turns, isStored: page.isStored) else { page.isUnreadable = true; return }
        // Hat der Nutzer inzwischen etwas geändert, zählt seine Fassung; die Schleife rechnet neu.
        guard page.recipe == recipe else { return }
        page.cornersAreChecked = true
        if detects { page.detected = result.recipe.quad }
        page.recipe = result.recipe
        page.preview = result.preview
        page.finished = result.finished
        page.finishedKey = ScanPage.Key(recipe: result.recipe, compression: compression)
        page.failedReads = result.isRead ? 0 : page.failedReads + 1
        // Nach 1, 2 und 4 Sekunden.
        page.nextRead = .now.addingTimeInterval(pow(2, Double(page.failedReads - 1)))
        if !searchWords.isEmpty { findMatches(on: page) }
        persist()
    }

    nonisolated private static func quickLook(_ url: URL, _ recipe: PageRecipe, detects: Bool) async -> (recipe: PageRecipe, preview: UIImage)? {
        guard let image = ImageTools.load(url, maxDimension: 1600) else { return nil }
        var recipe = recipe
        // Genauer prüft die Ecken gleich danach `fullPass`, während schon die nächste Seite aufgenommen wird.
        if detects, let quad = await CornerDetector.thorough(image, checksCorners: false) { recipe.quad = quad }
        return (recipe, UIImage(cgImage: PageProcessor.render(image, recipe)))
    }

    nonisolated private static func fullPass(_ url: URL, _ recipe: PageRecipe, _ compression: Compression, detects: Bool, turns: Bool, isStored: Bool) async -> (recipe: PageRecipe, preview: UIImage, finished: FinishedPage, isRead: Bool)? {
        guard let image = ImageTools.load(url) else { return nil }
        var recipe = recipe
        if detects, let quad = await CornerDetector.thorough(image) { recipe.quad = quad }
        let rendered = PageProcessor.render(image, recipe)
        let (page, needed, reading) = turns ? await TextReader.readUpright(rendered) : (rendered, 0, await TextReader.read(rendered))
        recipe.turns = (recipe.turns + needed) % 4
        let stored = isStored && recipe.leavesPageUnchanged ? try? Data(contentsOf: url) : nil
        guard let finished = stored.map({ FinishedPage(jpeg: $0, pixelWidth: image.width, pixelHeight: image.height, lines: reading.lines) })
                ?? PageProcessor.finish(page, color: recipe.color, compression: compression, lines: reading.lines) else { return nil }
        return (recipe, UIImage(cgImage: ImageTools.scaled(page, maxDimension: 1600)), finished, reading.isComplete)
    }

    // MARK: Name und Ziel

    private func readDetails() async {
        let lines = pages.first { $0.finished?.lines.isEmpty == false }?.finished?.lines ?? []
        var found: DocumentDetails
        if let entry {
            found = DocumentDetails(type: entry.type, issuer: entry.issuer, date: entry.date, typeIsSure: true, issuerIsSure: true)
        } else {
            if readLines != lines {
                let result = await DocumentReader.details(lines, known: library.issuers)
                guard !Task.isCancelled else { return }
                readLines = lines; readResult = result
            }
            found = readResult
        }
        guard !Task.isCancelled else { return }
        if customType { found.type = details.type; found.typeIsSure = true }
        if customIssuer { found.issuer = details.issuer; found.issuerIsSure = true }
        details = found
        updateSuggestions()
        detailsAreReady = true
    }

    private func updateSuggestions() {
        if !customName { name = FileNaming.name(date: details.date ?? .now, type: details.type, issuer: details.issuer) }
        if !customFavorite { favoriteID = library.suggestedFavorite(for: details) }
    }

    func rename(_ text: String) { name = text; customName = true }
    func setType(_ type: DocumentType) { details.type = type; details.typeIsSure = true; customType = true; updateSuggestions() }
    func setIssuer(_ issuer: String) {
        details.issuer = issuer.trimmingCharacters(in: .whitespaces).nonEmpty; details.issuerIsSure = true; customIssuer = true
        updateSuggestions()
    }
    func setFavorite(_ id: UUID?) { favoriteID = id; customFavorite = true }

    // MARK: Teilen

    /// Der aktuelle Stand zum Weitergeben, auch ohne ihn vorher zu sichern.
    var shared: SharedScan? { isReady && pages.contains { $0.finished != nil } ? SharedScan(pages: pages.compactMap(\.finished), name: FileNaming.sanitized(name)) : nil }

    // MARK: Sichern

    /// Schreibt das PDF. Erst wenn es sicher liegt, verlassen die Originale den laufenden Scan.
    func save() async -> Bool {
        guard isReady, !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        let all = Set(pages.map(\.id))
        let done = pages.filter { $0.finished != nil }, finished = done.compactMap(\.finished), title = name
        guard !finished.isEmpty, let pdf = await Task.detached(priority: .userInitiated, operation: { PDFWriter.pdf(finished, title: title) }).value else {
            problem = String(localized: "Das PDF konnte nicht erstellt werden."); return false
        }
        do {
            // Beim Bearbeiten zählt nur, was der Nutzer selbst eingetragen hat, sonst würde ein falsch erkannter Name gelernt.
            library.learn(issuer: details.issuerIsSure && (entry == nil || customIssuer) ? details.issuer : nil, from: finished[0].lines, favoriteID: favoriteID, favoriteWasChosen: customFavorite && entry == nil)
            let saved = try await library.store(pdf, name: name, details: details, pages: finished.map { $0.lines.map(\.text).joined(separator: "\n") }, favoriteID: favoriteID, replacing: entry,
                                                needsText: done.contains { $0.failedReads > 0 }, turnablePages: done.indices.filter { done[$0].failedReads > 0 && !done[$0].turnsAreManual })
            if entry != nil {
                await library.updateOriginals(of: saved, scan: pdf, pages: done.map { ($0.storedNumber, $0.recipe) })
            } else if settings.keepsOriginals {
                keepOriginals(of: done, scan: pdf, for: saved)
            }
        } catch { problem = error.localizedDescription; return false }
        if entry != nil { close() } else if all.isSuperset(of: pages.map(\.id)) { reset() } else {
            // Während des Sicherns aufgenommene Seiten beginnen einen neuen Scan.
            resetDetails()
            remove(all)
        }
        return true
    }

    /// Sichert im Hintergrund, wenn die Prüfung oder der Editor verlassen wird; bei einem gesicherten Dokument nur Änderungen.
    func saveOnLeaving() {
        guard let entry else { saveNewScan(); return }
        guard !isClosed, !isSaving else { return }
        isClosed = true
        let states = pages.map { PageState(id: $0.id, recipe: $0.recipe) }
        // Ohne Seiten bleibt das Dokument, wie es war.
        if loadedPages != nil, states.isEmpty { return }
        if name.trimmingCharacters(in: .whitespaces).isEmpty { name = entry.name }
        let changesPages = loadedPages.map { $0 != states } ?? false
        guard changesPages || name != entry.name || details.type != entry.type || details.issuer != entry.issuer || favoriteID != entry.favoriteID else { return }
        library.saveInBackground(entry.id) { [self] in
            // Nur neue Angaben: Das PDF bleibt unverändert.
            guard changesPages else { await library.updateDetails(of: entry, name: name, details: details, favoriteID: favoriteID); return }
            while !isReady, !pages.contains(where: \.isUnreadable) { work(); await worker?.value }
            // Eine unlesbare Seite darf nicht unbemerkt aus dem Dokument verschwinden.
            guard !pages.contains(where: \.isUnreadable) else { library.problem = String(localized: "Das PDF konnte nicht erstellt werden."); return }
            if await !save() { library.problem = problem }
        }
    }

    /// Misslingt es, bleiben die Seiten im laufenden Scan.
    private func saveNewScan() {
        guard !pages.isEmpty, !isSaving, leaving == nil else { return }
        let id = UUID()
        library.saveInBackground(id) { [self] in
            while !isReady, !pages.isEmpty { work(); await worker?.value }
            _ = await save()
            // Die Kamera ist verlassen; gemeldet wird in der Dokumentenliste.
            if let problem { library.problem = problem; self.problem = nil }
            leaving = nil
        }
        leaving = library.backgroundSave(id)
    }

    /// Das Dokument ist schon sicher; fehlt ein Original, wird das gemeldet, aber nichts zurückgenommen.
    private func keepOriginals(of done: [ScanPage], scan: Data, for saved: DocumentEntry) {
        let record = OriginalsRecord(pages: done.map { OriginalsRecord.Page(recipe: $0.recipe, detected: $0.detected, cornersAreManual: $0.cornersAreManual, turnsAreManual: $0.turnsAreManual, capture: $0.capture) }, scan: Originals.checksum(scan))
        do { try Originals.stage(done.map(\.original), record, for: saved.id) } catch { problem = error.localizedDescription }
        Task { await library.exportOriginals() }
    }

    // MARK: Unterbrochene Scans

    private var recordFile: URL { folder.appendingPathComponent("Scan.json") }

    private func persist() {
        guard entry == nil else { return }
        let records = pages.map { Record(id: $0.id, recipe: $0.recipe, cornersAreManual: $0.cornersAreManual, turnsAreManual: $0.turnsAreManual, detected: $0.detected, capture: $0.capture) }
        try? JSONEncoder().encode(records).write(to: recordFile, options: .atomic)
    }

    private func restore() {
        guard let data = try? Data(contentsOf: recordFile), let records = try? JSONDecoder().decode([Record].self, from: data) else { return }
        pages = records.compactMap { record in
            let url = folder.appendingPathComponent("\(record.id.uuidString).jpg")
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            let page = ScanPage(id: record.id, original: url, recipe: record.recipe)
            page.cornersAreManual = record.cornersAreManual; page.turnsAreManual = record.turnsAreManual; page.detected = record.detected; page.capture = record.capture
            return page
        }
        currentID = pages.last?.id
        restored = Set(pages.map(\.id))
        if !pages.isEmpty { work() }
    }

    private func apply(_ entry: DocumentEntry) {
        name = entry.name; favoriteID = entry.favoriteID
        customName = true; customFavorite = true
        details = DocumentDetails(type: customType ? details.type : entry.type, issuer: customIssuer ? details.issuer : entry.issuer, date: entry.date, typeIsSure: true, issuerIsSure: true)
    }

    func keepRestored() { restored = [] }

    /// Verwirft nur den alten Scan; inzwischen über das Teilen-Menü eingetroffene Seiten bleiben.
    func discardRestored() {
        let old = restored
        restored = []
        remove(old)
    }

    private func loadEntry(_ number: Int) {
        guard let opened = entry else { return }
        apply(opened)
        let folder = folder
        Task {
            // Läuft noch das Sichern vom letzten Bearbeiten, zählt erst der neue Stand.
            if let saving = library.backgroundSave(opened.id) {
                await saving.value
                if let current = library.entries.first(where: { $0.id == opened.id }) { entry = current; apply(current) }
            }
            guard !isClosed, let entry else { return }
            let files = await Task.detached(priority: .userInitiated) { () -> [(url: URL, isStored: Bool, number: Int)] in
                guard let document = PDFDocument(url: entry.url) else { return [] }
                let files = (0..<document.pageCount).compactMap { number -> (url: URL, isStored: Bool, number: Int)? in
                    let url = folder.appendingPathComponent("\(number).jpg")
                    guard let page = document.page(at: number) else { return nil }
                    if let data = PDFImages.storedJPEG(of: page), (try? data.write(to: url)) != nil { return (url, true, number) }
                    guard let image = PDFImages.image(of: page, maxDimension: 2500), let data = ImageTools.jpeg(image, quality: 0.92),
                          (try? data.write(to: url)) != nil else { return nil }
                    return (url, false, number)
                }
                // Fehlende Seiten gingen beim Sichern verloren.
                return files.count == document.pageCount ? files : []
            }.value
            guard !files.isEmpty else { problem = String(localized: "Das Dokument konnte nicht geöffnet werden."); return }
            pages = files.map { file in
                let page = ScanPage(original: file.url, recipe: PageRecipe(fillsCorners: settings.fillsCorners, isFinished: true), isManual: true)
                page.isStored = file.isStored; page.storedNumber = file.number
                // Beim Sichern war die Schrift nicht lesbar; das Drehen steht noch aus.
                page.turnsAreManual = entry.turnablePages?.contains(file.number) != true
                return page
            }
            loadedPages = pages.map { PageState(id: $0.id, recipe: $0.recipe) }
            currentID = pages[min(max(number, 1), pages.count) - 1].id
            readStoredMatches()
            work()
        }
    }
}

/// Schreibt das PDF erst, wenn im Teilen-Menü ein Ziel gewählt ist.
struct SharedScan: Transferable {
    let pages: [FinishedPage]
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { scan in
            guard let pdf = PDFWriter.pdf(scan.pages, title: scan.name) else { throw CocoaError(.fileWriteUnknown) }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent(scan.name + ".pdf")
            try pdf.write(to: file, options: .atomic)
            return SentTransferredFile(file)
        }
        .suggestedFileName { $0.name + ".pdf" }
    }
}
