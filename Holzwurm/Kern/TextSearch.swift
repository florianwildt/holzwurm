import Foundation

/// Volltextsuche über Namen und Seiteninhalte. Alle Suchwörter müssen vorkommen, Groß-/Kleinschreibung und Akzente zählen nicht.
enum TextSearch {
    struct Hit: Equatable, Sendable { var page: Int?; var snippet: String }

    /// Durchsuchbarer Text als Bytes: So bleibt die Suche auch bei Tausenden Dokumenten verzögerungsfrei.
    struct Index: Sendable {
        fileprivate let bytes: [UInt8]
        let pages: [String]
    }

    private static let locale = Locale(identifier: "de_DE")

    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale).precomposedStringWithCanonicalMapping
    }

    /// Durchsuchbare Fassung: Am Zeilenende getrennte Wörter zusätzlich zusammengesetzt.
    static func index(name: String, pages: [String]) -> Index {
        let text = pages.joined(separator: "\n")
        // Der reguläre Ausdruck ist teuer und nur bei Trennstrichen am Zeilenende nötig.
        let joined = text.contains("-\n") ? text.replacingOccurrences(of: "(\\p{L})-\\n(\\p{Ll})", with: "$1$2", options: .regularExpression) : text
        return Index(bytes: Array(folded(name.replacingOccurrences(of: "_", with: " ") + "\n" + name + "\n" + text + (joined == text ? "" : "\n" + joined)).utf8), pages: pages)
    }

    static func words(_ query: String) -> [String] { folded(query).split(whereSeparator: \.isWhitespace).map(String.init) }

    static func matches(_ index: Index, _ words: [String]) -> Bool {
        index.bytes.withUnsafeBytes { text in
            words.allSatisfy { word in
                var word = word
                return word.withUTF8 { memmem(text.baseAddress, text.count, $0.baseAddress, $0.count) != nil }
            }
        }
    }

    /// Fundstelle mit etwas Text darum herum.
    static func hit(_ words: [String], pages: [String]) -> Hit {
        for (number, page) in pages.enumerated() {
            for word in words {
                guard let range = page.range(of: word, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) else { continue }
                var start = page.index(range.lowerBound, offsetBy: -24, limitedBy: page.startIndex) ?? page.startIndex
                // Am Wortanfang beginnen.
                if start > page.startIndex, let space = page[start..<range.lowerBound].firstIndex(where: \.isWhitespace) { start = page.index(after: space) }
                let end = page.index(range.upperBound, offsetBy: 50, limitedBy: page.endIndex) ?? page.endIndex
                return Hit(page: number + 1, snippet: (start > page.startIndex ? "…" : "") + page[start..<end].replacingOccurrences(of: "\n", with: " ") + (end < page.endIndex ? "…" : ""))
            }
        }
        return Hit(page: nil, snippet: "")
    }

    /// Verteilt die Arbeit auf alle Kerne und behält die Reihenfolge. Bricht ab, sobald weitergetippt wird.
    @concurrent static func parallel<Item: Sendable, Result: Sendable>(_ items: [Item], _ work: @escaping @Sendable (Item) -> Result) async -> [Result] {
        let size = max(items.count / (ProcessInfo.processInfo.activeProcessorCount * 4), 16)
        return await withTaskGroup(of: (Int, [Result]).self) { group in
            for start in stride(from: 0, to: items.count, by: size) {
                group.addTask {
                    var results: [Result] = []
                    for item in items[start..<min(start + size, items.count)] {
                        if Task.isCancelled { break }
                        results.append(work(item))
                    }
                    return (start, results)
                }
            }
            var parts: [(Int, [Result])] = []
            for await part in group { parts.append(part) }
            return parts.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
    }
}
