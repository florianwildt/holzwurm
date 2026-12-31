import Foundation

/// Zielordner in „Dateien“. Der Zugriff bleibt über ein Lesezeichen über Neustarts erhalten.
struct Favorite: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var bookmark: Data
    /// Dokumente dieses Typs bzw. dieses Ausstellers landen automatisch hier.
    var type: DocumentType?
    var issuer: String?

    init?(folder: URL) {
        let accessing = folder.startAccessingSecurityScopedResource()
        defer { if accessing { folder.stopAccessingSecurityScopedResource() } }
        guard let data = try? folder.bookmarkData() else { return nil }
        bookmark = data
        name = folder.lastPathComponent
    }

    func matches(_ details: DocumentDetails) -> Bool {
        guard type != nil || issuer?.isEmpty == false else { return false }
        if let type, type != details.type { return false }
        if let issuer, !issuer.isEmpty { return details.issuer?.localizedCaseInsensitiveContains(issuer) == true }
        return true
    }
}

/// Schreibt PDFs koordiniert, damit iCloud Drive und andere Apps nie halbe Dateien sehen. Nicht auf dem Hauptthread aufrufen.
enum FolderAccess {
    static let localFolder = URL.documentsDirectory

    /// Eigener Ordner der App in iCloud Drive; nil ohne iCloud-Anmeldung.
    static func cloudFolder() -> URL? {
        FileManager.default.url(forUbiquityContainerIdentifier: nil)?.appendingPathComponent("Documents", isDirectory: true)
    }

    /// Legt die Daten ab und gibt den verwendeten Dateinamen zurück. `replacing` überschreibt genau diese eigene Datei,
    /// sonst wird bei gleichem Namen durchnummeriert.
    static func write(_ data: Data, name: String, to folder: URL, replacing: String? = nil) throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fileName = replacing ?? FileNaming.unique(name) { exists($0, in: folder) } + ".pdf"
        var coordination: NSError?, failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: folder.appendingPathComponent(fileName), options: .forReplacing, error: &coordination) { url in
            do { try data.write(to: url, options: .atomic) } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }
        return fileName
    }

    static func write(_ data: Data, name: String, to favorite: Favorite, replacing: String? = nil) throws -> (fileName: String, bookmark: Data?) {
        var stale = false
        let folder = try URL(resolvingBookmarkData: favorite.bookmark, bookmarkDataIsStale: &stale)
        let accessing = folder.startAccessingSecurityScopedResource()
        defer { if accessing { folder.stopAccessingSecurityScopedResource() } }
        // Ein gelöschter Zielordner soll auffallen und nicht still neu entstehen.
        guard (try? folder.checkResourceIsReachable()) == true else { throw CocoaError(.fileNoSuchFile) }
        return (try write(data, name: name, to: folder, replacing: replacing), stale ? try? folder.bookmarkData() : nil)
    }

    /// Entfernt eine Kopie nach dem Verschieben. Falsch, wenn sie inzwischen anders ist als `data`; dann bleibt sie liegen.
    static func delete(_ fileName: String, in favorite: Favorite, ifEqualTo data: Data) throws -> Bool {
        var stale = false
        let folder = try URL(resolvingBookmarkData: favorite.bookmark, bookmarkDataIsStale: &stale)
        let accessing = folder.startAccessingSecurityScopedResource()
        defer { if accessing { folder.stopAccessingSecurityScopedResource() } }
        guard exists(fileName, in: folder) else { return true }
        var coordination: NSError?, found: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: folder.appendingPathComponent(fileName), error: &coordination) { url in found = Result { try Data(contentsOf: url) } }
        if let coordination { throw coordination }
        guard try found?.get() == data else { return false }
        try delete(fileName, in: folder)
        return true
    }

    static func rename(_ fileName: String, to name: String, in folder: URL) throws -> String {
        guard fileName != name + ".pdf" else { return fileName }
        let source = folder.appendingPathComponent(fileName), target = FileNaming.unique(name) { $0 != fileName && exists($0, in: folder) } + ".pdf"
        var coordination: NSError?, failure: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: source, options: .forMoving, writingItemAt: folder.appendingPathComponent(target), options: .forReplacing, error: &coordination) { from, to in
            do { try FileManager.default.moveItem(at: from, to: to); coordinator.item(at: from, didMoveTo: to) } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }
        return target
    }

    static func delete(_ fileName: String, in folder: URL) throws {
        var coordination: NSError?, failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: folder.appendingPathComponent(fileName), options: .forDeleting, error: &coordination) { url in
            do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {} catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }
    }

    /// Auch in iCloud liegende, noch nicht geladene Dateien zählen als vorhanden.
    private static func exists(_ fileName: String, in folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(fileName).path) || FileManager.default.fileExists(atPath: folder.appendingPathComponent(".\(fileName).icloud").path)
    }
}
