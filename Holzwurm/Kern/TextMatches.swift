import CoreGraphics
import CoreText
import Foundation
import PDFKit

/// Fundstellen der Suchwörter auf einer Seite, in Lesereihenfolge.
enum TextMatches {
    /// Flächen einer Fundstelle, Ursprung oben links, Werte von 0 bis 1. Ein am Zeilenende getrenntes Wort hat zwei.
    typealias Match = [CGRect]

    private struct Token { var text: String; var box: CGRect }

    static func find(_ words: [String], in lines: [TextLine]) -> [Match] {
        guard !words.isEmpty else { return [] }
        let rows = lines.map(tokens)
        var matches: [Match] = []
        for (number, row) in rows.enumerated() {
            for token in row { matches += ranges(of: words, in: token.text).map { [part($0, of: token)] } }
            guard number + 1 < rows.count, let last = row.last, let next = rows[number + 1].first,
                  last.text.hasSuffix("-"), last.text.dropLast().last?.isLetter == true, next.text.first?.isLowercase == true else { continue }
            let cut = last.text.count - 1
            for range in ranges(of: words, in: last.text.dropLast() + next.text) where range.lowerBound < cut && range.upperBound > cut {
                matches.append([part(range.lowerBound..<cut + 1, of: last), part(0..<range.upperBound - cut, of: next)])
            }
        }
        return matches
    }

    /// Fundstellen im unsichtbaren Text eines PDFs, je Seitennummer ab 0. Gedrehte Seiten und solche ohne Text fehlen.
    static func find(_ words: [String], in url: URL) -> [Int: [Match]] {
        guard let document = PDFDocument(url: url) else { return [:] }
        var found: [Int: [Match]] = [:]
        for number in 0..<document.pageCount {
            guard let page = document.page(at: number), page.rotation == 0, let text = page.string, !text.isEmpty else { continue }
            let area = page.bounds(for: .mediaBox)
            guard area.width > 0, area.height > 0 else { continue }
            func box(_ range: Range<String.Index>) -> CGRect {
                guard let bounds = page.selection(for: NSRange(range, in: text))?.bounds(for: page), !bounds.isEmpty else { return .null }
                return CGRect(x: (bounds.minX - area.minX) / area.width, y: (area.maxY - bounds.maxY) / area.height, width: bounds.width / area.width, height: bounds.height / area.height)
            }
            let rows = text.split(whereSeparator: \.isNewline)
            let lines = rows.indices.map { row -> TextLine in
                // Die Lage ist nur in Zeilen mit einer Fundstelle nötig, auch wenn das Wort über den Zeilenwechsel reicht.
                let matters = !ranges(of: words, in: String(rows[row])).isEmpty || rows[row].hasSuffix("-") || (row > 0 && rows[row - 1].hasSuffix("-"))
                let boxes = matters ? rows[row].split(whereSeparator: \.isWhitespace).map { box($0.startIndex..<$0.endIndex) } : nil
                return TextLine(text: String(rows[row]), box: .zero, confidence: 1, wordBoxes: boxes)
            }
            found[number] = find(words, in: lines).filter { match in match.allSatisfy { !$0.isNull && !$0.isEmpty } }
        }
        return found
    }

    /// Wörter einer Zeile; ohne eigene Lage wird sie aus der Zeile geschätzt.
    private static func tokens(_ line: TextLine) -> [Token] {
        let parts = line.text.split(whereSeparator: \.isWhitespace)
        if let boxes = line.wordBoxes, boxes.count == parts.count { return zip(parts, boxes).map { Token(text: String($0), box: $1) } }
        let whole = Token(text: line.text, box: line.box)
        return parts.map { word in
            let from = line.text.distance(from: line.text.startIndex, to: word.startIndex)
            return Token(text: String(word), box: part(from..<from + word.count, of: whole))
        }
    }

    /// Zeichenbereiche aller Suchwörter; überlappende zählen als eine Fundstelle.
    private static func ranges(of words: [String], in text: String) -> [Range<Int>] {
        var found: [Range<Int>] = []
        for word in words {
            var start = text.startIndex
            while start < text.endIndex, let range = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], range: start..<text.endIndex), !range.isEmpty {
                let lower = text.distance(from: text.startIndex, to: range.lowerBound)
                found.append(lower..<lower + text.distance(from: range.lowerBound, to: range.upperBound))
                start = range.upperBound
            }
        }
        return found.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { merged, range in
            if let last = merged.last, range.lowerBound < last.upperBound { merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound) } else { merged.append(range) }
        }
    }

    private static func part(_ range: Range<Int>, of token: Token) -> CGRect {
        let box = token.box, all = width(token.text[...])
        // Senkrechte Schrift lässt sich nicht entlang der Breite teilen.
        guard range.count < token.text.count, all > 0, box.width > box.height * 0.7 else { return box }
        let from = width(token.text.prefix(range.lowerBound)) / all, to = width(token.text.prefix(range.upperBound)) / all
        return CGRect(x: box.minX + from * box.width, y: box.minY, width: (to - from) * box.width, height: box.height)
    }

    private static func width(_ text: Substring) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let font = CTFontCreateWithName("Helvetica" as CFString, 20, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(text), attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }
}
