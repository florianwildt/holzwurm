import Foundation
import PDFKit

/// Seitentexte je Dokument in einer eigenen Datei. So liest der App-Start nur die Liste, und beim Sichern wird nur ein Dokument geschrieben.
enum PageTexts {
    private struct Stored: Codable { var revision: Int; var pages: [String] }
    private static let folder = URL.applicationSupportDirectory.appendingPathComponent("Texte", isDirectory: true)

    private static func file(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    static func save(_ pages: [String], for entry: DocumentEntry) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(Stored(revision: entry.textRevision ?? 0, pages: pages)).write(to: file(entry.id), options: .atomic)
    }

    /// Fehlt die Datei oder gehört sie zu einem älteren Stand, zählt der Text im PDF. Nicht auf dem Hauptthread aufrufen.
    static func load(_ entry: DocumentEntry) -> [String] {
        if let data = try? Data(contentsOf: file(entry.id)), let stored = try? JSONDecoder().decode(Stored.self, from: data), stored.revision == entry.textRevision ?? 0 { return stored.pages }
        guard let document = PDFDocument(url: entry.url) else { return [] }
        let pages = (0..<document.pageCount).map { document.page(at: $0)?.string ?? "" }
        try? save(pages, for: entry)
        return pages
    }

    static func delete(_ id: UUID) { try? FileManager.default.removeItem(at: file(id)) }
}
