import Foundation

/// Volltextsuche über Namen und Seiteninhalte. Alle Suchwörter müssen vorkommen, Groß-/Kleinschreibung und Akzente zählen nicht.
enum TextSearch {
    struct Hit: Equatable, Sendable { var page: Int?; var snippet: String }

    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "de_DE"))
    }

    /// Durchsuchbare Fassung: Am Zeilenende getrennte Wörter zusätzlich zusammengesetzt.
    static func index(name: String, pages: [String]) -> String {
        let text = pages.joined(separator: "\n")
        let joined = text.replacingOccurrences(of: "(\\p{L})-\\n(\\p{Ll})", with: "$1$2", options: .regularExpression)
        return folded(name.replacingOccurrences(of: "_", with: " ") + "\n" + name + "\n" + text + (joined == text ? "" : "\n" + joined))
    }

    static func words(_ query: String) -> [String] { folded(query).split(whereSeparator: \.isWhitespace).map(String.init) }

    static func matches(_ index: String, _ words: [String]) -> Bool { words.allSatisfy { index.contains($0) } }

    /// Fundstelle mit etwas Text darum herum.
    static func hit(_ words: [String], pages: [String]) -> Hit {
        for (number, page) in pages.enumerated() {
            let flat = page.replacingOccurrences(of: "\n", with: " ")
            for word in words {
                guard let range = flat.range(of: word, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) else { continue }
                var start = flat.index(range.lowerBound, offsetBy: -24, limitedBy: flat.startIndex) ?? flat.startIndex
                // Am Wortanfang beginnen.
                if start > flat.startIndex, let space = flat[start..<range.lowerBound].firstIndex(of: " ") { start = flat.index(after: space) }
                let end = flat.index(range.upperBound, offsetBy: 50, limitedBy: flat.endIndex) ?? flat.endIndex
                return Hit(page: number + 1, snippet: (start > flat.startIndex ? "…" : "") + flat[start..<end] + (end < flat.endIndex ? "…" : ""))
            }
        }
        return Hit(page: nil, snippet: "")
    }
}
