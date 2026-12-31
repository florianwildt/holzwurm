import CoreGraphics
import Foundation
import Vision

/// Eine erkannte Zeile mit ihrer Lage auf der Seite, Ursprung oben links, Werte von 0 bis 1.
struct TextLine: Codable, Equatable, Sendable {
    var text: String
    var box: CGRect
    var confidence: Float
    /// Lage der durch Leerraum getrennten Wörter, wenn Vision sie kennt.
    var wordBoxes: [CGRect]?
}

/// Texterkennung mit Apple Vision, gedruckt und handschriftlich.
enum TextReader {
    struct Reading: Sendable {
        var lines: [TextLine]
        /// Vierteldrehungen im Uhrzeigersinn, mit denen die Schrift aufrecht steht; nil ohne genügend Text für ein sicheres Urteil.
        var uprightTurns: Int?
        /// Falsch, wenn Vision mindestens einen Abschnitt nicht lesen konnte. Eine Seite ohne Schrift ist dagegen vollständig gelesen.
        var isComplete = true
    }

    static func read(_ image: CGImage) async -> Reading {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = [Locale.Language(identifier: "de-DE"), Locale.Language(identifier: "en-US")]
        var lines: [TextLine] = [], votes = [0, 0, 0, 0], isComplete = true
        for part in parts(of: image) {
            guard let piece = part == .full ? image : image.cropping(to: CGRect(x: part.minX * CGFloat(image.width), y: part.minY * CGFloat(image.height), width: part.width * CGFloat(image.width), height: part.height * CGFloat(image.height)).integral) else { continue }
            guard let found = try? await ImageRequestHandler(piece).perform(request) else { isComplete = false; continue }
            func placed(_ local: CGRect) -> CGRect { CGRect(x: part.minX + local.minX * part.width, y: part.minY + (1 - local.maxY) * part.height, width: local.width * part.width, height: local.height * part.height) }
            for observation in found {
                guard let candidate = observation.topCandidates(1).first else { continue }
                let local = observation.boundingBox.cgRect
                let box = placed(local)
                // In der Überlappung zählt jede Zeile einmal, und zwar aus dem Abschnitt, in dem sie weiter innen liegt.
                guard part.owns(box) else { continue }
                let text = isGarbled(candidate.string) ? await readAgain(candidate.string, at: local, in: piece, request) ?? candidate.string : candidate.string
                let words = text.split(whereSeparator: \.isWhitespace), boxes = text == candidate.string ? words.compactMap { candidate.boundingBox(for: $0.startIndex..<$0.endIndex)?.boundingBox.cgRect } : []
                lines.append(TextLine(text: text, box: box, confidence: candidate.confidence, wordBoxes: boxes.count == words.count ? boxes.map(placed) : nil))
                guard candidate.confidence >= 0.4 else { continue }
                // Die Ecken folgen der Leserichtung und verraten so, wie herum die Zeile steht.
                let angle = atan2((observation.topRight.y - observation.topLeft.y) * CGFloat(piece.height), (observation.topRight.x - observation.topLeft.x) * CGFloat(piece.width))
                votes[((Int((angle / (.pi / 2)).rounded()) % 4) + 4) % 4] += candidate.string.filter(\.isLetter).count
            }
            for (text, confidence, local) in await skipped(in: piece, besides: found.map(\.boundingBox.cgRect), request) {
                let line = TextLine(text: text, box: placed(local), confidence: confidence)
                guard part.owns(line.box) else { continue }
                lines.insert(line, at: lines.firstIndex { $0.box.minY > line.box.midY } ?? lines.endIndex)
            }
        }
        let best = votes.indices.max { votes[$0] < votes[$1] } ?? 0, total = votes.reduce(0, +)
        return Reading(lines: lines, uprightTurns: votes[best] >= 12 && votes[best] * 10 >= total * 7 ? best : nil, isComplete: isComplete)
    }

    /// Liest eine Seite und dreht sie vorher richtig herum, wenn die Schrift das sicher verrät. `turns` sind die dafür nötigen Vierteldrehungen.
    static func readUpright(_ image: CGImage) async -> (image: CGImage, turns: Int, reading: Reading) {
        let reading = await read(image)
        guard let turns = reading.uprightTurns, turns != 0 else { return (image, 0, reading) }
        let turned = ImageTools.rotated(image, quarterTurns: turns)
        return (turned, turns, await read(turned))
    }

    /// Vision ersetzt oder ergänzt am Ende von Zahlen manchmal Zeichen: „28/07/202ął“, „16.11.2015îŘŚ“.
    /// Oder es hängt einem Datum eine Ziffer an: „2026-03-081“, „08.03.20261“.
    private static func isGarbled(_ text: String) -> Bool { garbledPart(of: text) != nil }

    /// Ab wo eine Zeile nicht mehr verlässlich ist. Welche Ziffer eines zu langen Datums falsch ist, bleibt offen; deshalb zählt dort der ganze letzte Teil.
    static func garbledPart(of text: String) -> Range<String.Index>? {
        if let match = text.firstMatch(of: #/\d[\u{00C0}-\u{017F}]/#) { return match.range }
        let day = #/(?:^|[^\d\-.\/])(?:(?:19|20)\d{2}-(?:0\d|1[0-2])-|(?:0?[1-9]|[12]\d|3[01])(?:\.\s?(?:0?[1-9]|1[0-2])\.\s?|\/(?:0?[1-9]|[12]\d|3[01])\/|-(?:0?[1-9]|1[0-2])-|\.?\s\p{L}{3,9}\.?\s)(?=(?:19|20)\d{3}(?!\d)))(\d{3}|\d{5})(?![\d\-.\/]\d|\d)/#
        for match in text.matches(of: day) {
            // Beleg-, Artikel- und Kontonummern sehen manchmal genauso aus.
            let before = text[..<match.range.lowerBound].lowercased()
            if before.contains(#/(?:nr|no|nos|num\p{L}*|n[°º]|nº|nummer|\p{L}+nummer|art|artikel|item|sku|konto|account|ref\p{L}*|id|iban|tel|č|br)[^\p{L}\d]*$/#) { continue }
            return match.1.startIndex..<match.1.endIndex
        }
        return nil
    }

    /// Der enge Ausschnitt allein wird meist richtig gelesen. Er gilt nur, wenn der unversehrte Anfang übereinstimmt.
    private static func readAgain(_ text: String, at local: CGRect, in piece: CGImage, _ request: RecognizeTextRequest) async -> String? {
        let width = CGFloat(piece.width), height = CGFloat(piece.height), rim = local.height * height * 0.4
        let area = CGRect(x: local.minX * width, y: (1 - local.maxY) * height, width: local.width * width, height: local.height * height).insetBy(dx: -rim, dy: -rim).integral
        guard let cut = garbledPart(of: text), let crop = piece.cropping(to: area) else { return nil }
        let intact = text[..<cut.lowerBound], found = (try? await ImageRequestHandler(crop).perform(request)) ?? []
        return found.compactMap { $0.topCandidates(1).first?.string }.first { $0.hasPrefix(intact) && $0.count > intact.count && !isGarbled($0) }
    }

    /// Vision lässt selten eine gut lesbare Zeile ganz aus. Die schnelle Suche nach Schriftstellen findet sie, der enge Ausschnitt wird dann gelesen.
    private static func skipped(in piece: CGImage, besides known: [CGRect], _ request: RecognizeTextRequest) async -> [(text: String, confidence: Float, box: CGRect)] {
        let width = CGFloat(piece.width), height = CGFloat(piece.height)
        guard !known.isEmpty, let places = try? await ImageRequestHandler(piece).perform(DetectTextRectanglesRequest()) else { return [] }
        func isKnown(_ box: CGRect) -> Bool { known.contains { let shared = $0.intersection(box); return !shared.isNull && shared.width * shared.height > box.width * box.height * 0.2 } }
        // Nur waagerechte Zeilen: Quer liegende Seiten werden nach dem Drehen noch einmal gelesen.
        let missing = places.map(\.boundingBox.cgRect).filter { $0.width * width > $0.height * height * 2.5 && !isKnown($0) }
        // Viele solche Stellen sind Muster oder Fotos, keine ausgelassenen Zeilen.
        guard missing.count <= 8 else { return [] }
        var result: [(text: String, confidence: Float, box: CGRect)] = []
        for place in missing {
            let rim = place.height * height
            let area = CGRect(x: place.minX * width, y: (1 - place.maxY) * height, width: place.width * width, height: rim).insetBy(dx: -rim, dy: -rim).integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
            guard let crop = piece.cropping(to: area), let found = try? await ImageRequestHandler(crop).perform(request) else { continue }
            for observation in found {
                guard let candidate = observation.topCandidates(1).first, candidate.confidence >= 0.4, !isGarbled(candidate.string) else { continue }
                let local = observation.boundingBox.cgRect
                let box = CGRect(x: (area.minX + local.minX * area.width) / width, y: 1 - (area.minY + (1 - local.minY) * area.height) / height, width: local.width * area.width / width, height: local.height * area.height / height)
                // Der Rand des Ausschnitts zeigt Teile der Nachbarzeilen; sie sind schon gelesen.
                guard box.intersects(place), !isKnown(box), !result.contains(where: { $0.box.intersects(box) }) else { continue }
                result.append((candidate.string, candidate.confidence, box))
            }
        }
        return result
    }

    /// Vision verkleinert sehr lange Seiten so stark, dass Schrift verloren geht. Lange Bons werden deshalb in Abschnitten gelesen,
    /// die sich überlappen.
    private static func parts(of image: CGImage) -> [CGRect] {
        let w = CGFloat(image.width), h = CGFloat(image.height), ratio = max(w, h) / min(w, h)
        guard ratio > 2.2 else { return [.full] }
        let count = Int((ratio / 1.5).rounded(.up)), step = 1 / CGFloat(count), rim = overlap * step
        return (0..<count).map { i in
            let from = max(CGFloat(i) * step - rim, 0), to = min(CGFloat(i + 1) * step + rim, 1)
            return h > w ? CGRect(x: 0, y: from, width: 1, height: to - from) : CGRect(x: from, y: 0, width: to - from, height: 1)
        }
    }

    fileprivate static let overlap: CGFloat = 0.15
}

private extension CGRect {
    static let full = CGRect(x: 0, y: 0, width: 1, height: 1)

    /// Gehört eine Zeile zu diesem Abschnitt? Maßgeblich ist ihre Mitte; der überlappende Rand gehört je zur Hälfte beiden Nachbarn.
    func owns(_ box: CGRect) -> Bool {
        func inside(_ value: CGFloat, _ from: CGFloat, _ to: CGFloat) -> Bool {
            let length = to - from, edges = (from > 0 ? 1 : 0) + (to < 1 ? 1 : 0)
            let rim = length * TextReader.overlap / (1 + CGFloat(edges) * TextReader.overlap)
            return (from <= 0 || value >= from + rim) && (to >= 1 || value < to - rim)
        }
        return inside(box.midX, minX, maxX) && inside(box.midY, minY, maxY)
    }
}
