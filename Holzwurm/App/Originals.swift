import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Wo die Originalfotos eines Dokuments liegen.
struct OriginalsPlace: Codable, Equatable, Sendable {
    var folder: String
    var isInCloud: Bool
}

/// Beschreibt neben den Originalfotos, wie daraus der Scan wurde. So lassen sich Original und Ergebnis später vergleichen.
struct OriginalsRecord: Codable, Sendable {
    struct Page: Codable, Sendable {
        /// Dateiname des Originals; nil bei Seiten ohne Original.
        var file: String?
        var recipe: PageRecipe
        /// Automatisch erkannte Ecken, auch wenn der Nutzer sie danach verschoben hat.
        var detected: Quad?
        var cornersAreManual = false
        var turnsAreManual = false
        /// Spätere Bearbeitungen des gesicherten Scans, der Reihe nach.
        var edits: [PageRecipe] = []
        /// Protokoll des Auslösers, damit sich verpasste Aufnahmen später erklären lassen.
        var capture: CaptureReport?
    }
    /// Seiten in der Reihenfolge des PDFs.
    var pages: [Page]
    /// Prüfsumme des PDFs. Damit passt die Zuordnung auch, wenn es in „Dateien“ umbenannt wurde.
    var scan = ""
}

/// Bewahrt Originalfotos auf: erst unverändert in der App, danach leicht komprimiert in „Originale“ neben den PDFs.
/// Nicht auf dem Hauptthread aufrufen, ausgenommen `stage`.
enum Originals {
    private static let waiting = URL.applicationSupportDirectory.appendingPathComponent("Originale", isDirectory: true)
    private static let recordName = "Scan.json"

    static func checksum(_ pdf: Data) -> String { SHA256.hash(data: pdf).map { String(format: "%02x", $0) }.joined() }

    // MARK: Vormerken

    /// Verschiebt die Fotos aus dem laufenden Scan. Dauert auch bei vielen Seiten nur einen Augenblick.
    static func stage(_ photos: [URL], _ record: OriginalsRecord, for id: UUID) throws {
        let folder = waiting.appendingPathComponent(id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var record = record
        for (number, photo) in photos.enumerated() {
            let file = "\(number + 1).jpg"
            try FileManager.default.moveItem(at: photo, to: folder.appendingPathComponent(file))
            record.pages[number].file = file
        }
        // Zuletzt: Ordner ohne Beschreibung gelten als unvollständig.
        try write(record, to: folder)
    }

    static func staged() -> [UUID] {
        ((try? FileManager.default.contentsOfDirectory(atPath: waiting.path)) ?? []).compactMap(UUID.init)
    }

    static func discard(_ id: UUID) { try? FileManager.default.removeItem(at: waiting.appendingPathComponent(id.uuidString)) }

    // MARK: Ablegen

    /// Komprimiert vorgemerkte Fotos und legt sie unter dem Namen des Dokuments ab.
    static func place(_ id: UUID, name: String, usesCloud: Bool) throws -> OriginalsPlace {
        let source = waiting.appendingPathComponent(id.uuidString, isDirectory: true)
        var record = try read(source)
        for (number, page) in record.pages.enumerated() {
            guard let file = page.file, file.hasSuffix(".jpg") else { continue }
            let small = "\(number + 1).heic"
            // Klappt die Umwandlung nicht, bleibt das Foto unverändert erhalten.
            guard compress(source.appendingPathComponent(file), to: source.appendingPathComponent(small)) else { continue }
            record.pages[number].file = small
        }
        try write(record, to: source)
        let used = Set(record.pages.compactMap(\.file) + [recordName])
        for file in try FileManager.default.contentsOfDirectory(atPath: source.path) where !used.contains(file) { try FileManager.default.removeItem(at: source.appendingPathComponent(file)) }

        let cloud = usesCloud ? root(inCloud: true) : nil
        guard let target = cloud ?? root(inCloud: false) else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let folder = free(name, in: target)
        try move(source, to: target.appendingPathComponent(folder, isDirectory: true))
        return OriginalsPlace(folder: folder, isInCloud: cloud != nil)
    }

    /// HEIC in voller Auflösung: deutlich kleiner als das Kamerabild, feine Schrift und Papierkanten bleiben erhalten.
    private static func compress(_ photo: URL, to target: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(photo as CFURL, nil),
              let destination = CGImageDestinationCreateWithURL(target as CFURL, UTType.heic.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImageFromSource(destination, source, 0, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }

    // MARK: Ändern

    /// Gleicht die Zuordnung an ein bearbeitetes Dokument an. `pages` nennt je Seite des neuen PDFs die bisherige Seite und die Bearbeitung.
    static func update(_ place: OriginalsPlace, scan: String, pages: [(number: Int?, edit: PageRecipe)]) throws {
        guard let folder = root(inCloud: place.isInCloud)?.appendingPathComponent(place.folder, isDirectory: true) else { return }
        var record = try read(folder)
        let old = record.pages
        record.scan = scan
        record.pages = pages.map { page in
            guard let number = page.number, old.indices.contains(number) else { return OriginalsRecord.Page(recipe: page.edit) }
            var kept = old[number]
            if !page.edit.leavesPageUnchanged { kept.edits.append(page.edit) }
            return kept
        }
        try write(record, to: folder)
        // Gelöschte Seiten verschwinden auch als Original.
        let kept = Set(record.pages.compactMap(\.file))
        for file in old.compactMap(\.file) where !kept.contains(file) { try FolderAccess.delete(file, in: folder) }
    }

    static func rename(_ place: OriginalsPlace, to name: String) throws -> OriginalsPlace {
        guard place.folder != name, let root = root(inCloud: place.isInCloud) else { return place }
        let folder = free(name, in: root, except: place.folder)
        guard folder != place.folder else { return place }
        try move(root.appendingPathComponent(place.folder, isDirectory: true), to: root.appendingPathComponent(folder, isDirectory: true))
        return OriginalsPlace(folder: folder, isInCloud: place.isInCloud)
    }

    static func delete(_ place: OriginalsPlace) throws {
        guard let root = root(inCloud: place.isInCloud) else { return }
        try FolderAccess.delete(place.folder, in: root)
    }

    // MARK: Dateien

    private static func root(inCloud: Bool) -> URL? {
        (inCloud ? FolderAccess.cloudFolder() : FolderAccess.localFolder)?.appendingPathComponent("Originale", isDirectory: true)
    }

    private static func free(_ name: String, in root: URL, except own: String? = nil) -> String {
        var result = name, number = 2
        while result != own, FileManager.default.fileExists(atPath: root.appendingPathComponent(result).path) { result = "\(name)_\(number)"; number += 1 }
        return result
    }

    private static func move(_ source: URL, to target: URL) throws {
        var coordination: NSError?, failure: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: source, options: .forMoving, writingItemAt: target, options: .forReplacing, error: &coordination) { from, to in
            do { try FileManager.default.moveItem(at: from, to: to); coordinator.item(at: from, didMoveTo: to) } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }
    }

    private static func read(_ folder: URL) throws -> OriginalsRecord {
        var coordination: NSError?, result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: folder.appendingPathComponent(recordName), error: &coordination) { url in result = Result { try Data(contentsOf: url) } }
        if let coordination { throw coordination }
        return try JSONDecoder().decode(OriginalsRecord.self, from: result.get())
    }

    private static func write(_ record: OriginalsRecord, to folder: URL) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(record)
        var coordination: NSError?, failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: folder.appendingPathComponent(recordName), options: .forReplacing, error: &coordination) { url in
            do { try data.write(to: url, options: .atomic) } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }
    }
}
