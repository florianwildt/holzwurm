import Foundation

/// Übergabe aus dem Teilen-Menü: Die Erweiterung legt Dateien im gemeinsamen Ordner ab, die App holt sie beim Öffnen ab.
enum Inbox {
    struct Item: Sendable {
        var url: URL
        var name: String
        var isPDF: Bool { url.pathExtension.lowercased() == "pdf" }
    }

    /// Nil, wenn die App-Gruppe fehlt.
    private static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.de.holzwurm.scanner")?.appendingPathComponent("Eingang", isDirectory: true)
    }
    private static let unfinished = "unfertig-"

    /// Neuer Ordner für eine Übergabe. Bis `finish` sieht ihn die App nicht.
    static func begin() throws -> URL {
        guard let folder else { throw CocoaError(.fileNoSuchFile) }
        let batch = folder.appendingPathComponent("\(unfinished)\(Int(Date.now.timeIntervalSince1970 * 1000))-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: batch, withIntermediateDirectories: true)
        return batch
    }

    /// Die vorangestellte Nummer hält die Reihenfolge.
    static func file(_ number: Int, name: String, extension type: String, in batch: URL) -> URL {
        let clean = name.replacingOccurrences(of: "/", with: "-").prefix(80)
        return batch.appendingPathComponent(String(format: "%04d_", number) + clean).appendingPathExtension(type)
    }

    static func finish(_ batch: URL) throws {
        let name = String(batch.lastPathComponent.dropFirst(unfinished.count))
        try FileManager.default.moveItem(at: batch, to: batch.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true))
    }

    static func items() -> [Item] {
        guard let folder else { return [] }
        return contents(folder).filter { !$0.lastPathComponent.hasPrefix(unfinished) }.flatMap(contents).map {
            Item(url: $0, name: String($0.deletingPathExtension().lastPathComponent.dropFirst(5)))
        }
    }

    /// Räumt leere und vor über einem Tag abgebrochene Übergaben weg.
    static func cleanUp() {
        guard let folder else { return }
        for batch in contents(folder) {
            let created = (try? batch.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .now
            let isAbandoned = batch.lastPathComponent.hasPrefix(unfinished) ? created < .now.addingTimeInterval(-86_400) : contents(batch).isEmpty
            if isAbandoned { try? FileManager.default.removeItem(at: batch) }
        }
    }

    private static func contents(_ folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
