import CoreGraphics
import Foundation
import Vision

/// Inhalt eines Blatts, an dem es sich unabhängig von Lage, Drehung und Abstand wiedererkennen lässt: die gelesenen Wörter und
/// ihre Stelle auf der entzerrten Seite.
struct SheetPrint: Codable, Sendable {
    struct Word: Codable, Sendable { var text: String; var place: CGPoint; var height: CGFloat }
    var words: [Word]
    var picture: SheetPicture?

    /// So viele Wörter braucht der Vergleich am Text.
    static let few = 8

    enum Verdict: Sendable { case same, unclear, new }

    /// `quad`: Ecken des Blatts im Bild.
    static func read(_ image: CGImage, _ quad: Quad) async -> SheetPrint? {
        let page = ImageTools.scaled(ImageTools.cropped(image, to: quad), maxDimension: 1600)
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Die Sprachkorrektur rät bei unscharfen Wörtern und kostet Zeit.
        request.usesLanguageCorrection = false
        request.recognitionLanguages = [Locale.Language(identifier: "de-DE"), Locale.Language(identifier: "en-US")]
        guard let lines = try? await ImageRequestHandler(page).perform(request) else { return nil }
        let words = lines.flatMap { line -> [Word] in
            guard let candidate = line.topCandidates(1).first, candidate.confidence >= 0.4 else { return [] }
            return candidate.string.split(whereSeparator: \.isWhitespace).compactMap { part in
                let text = part.lowercased().filter { $0.isLetter || $0.isNumber }
                guard text.count >= 2, let box = candidate.boundingBox(for: part.startIndex..<part.endIndex)?.boundingBox.cgRect else { return nil }
                return Word(text: text, place: CGPoint(x: box.midX, y: 1 - box.midY), height: min(box.width * CGFloat(page.width), box.height * CGFloat(page.height)) / CGFloat(max(page.width, page.height)))
            }
        }
        return SheetPrint(words: words, picture: SheetPicture(page))
    }

    struct Match: Sendable {
        /// Wörter, die auf beiden Blättern an derselben Stelle stehen.
        var same = 0
        /// Stellen, an denen beide Blätter etwas anderes zeigen.
        var different = 0
        /// Darunter Zahlen mit anderen Ziffern; `doubtful` sind die, bei denen eine einzelne Ziffer verlesen sein kann.
        var numbers = 0, doubtful = 0
        /// Wörter, an deren Stelle auf dem anderen Blatt nichts steht.
        var alone = 0
        /// Wörter des Blatts mit weniger Text.
        var count = 0
    }

    /// Im Zweifel nie „gleich“: Ein doppeltes Blatt ist schnell gelöscht, ein übersehenes fehlt im Dokument.
    func verdict(against other: SheetPrint) -> Verdict {
        let few = Self.few
        guard max(words.count, other.words.count) >= few else {
            guard let picture, let old = other.picture, min(picture.strength, old.strength) >= 0.012 else { return .new }
            return picture.likeness(to: old) > 0.8 ? .same : .new
        }
        // Eines von beiden hat Text, das andere kaum: ein verwackeltes Bild oder ein anderes Blatt.
        guard min(words.count, other.words.count) >= few else { return .unclear }
        let match = compared(to: other)
        guard match.same >= few, match.same * 10 >= match.count * 6 else { return match.count < 20 && match.same * 2 >= match.count ? .unclear : .new }
        // Gleicher Vordruck, aber andere Zahlen, andere Wörter oder ausgefüllte Felder.
        return match.numbers == 0 && match.doubtful <= 2 && match.different - match.doubtful <= max(1, match.same / 12) && match.alone <= 3 ? .same : .unclear
    }

    func compared(to other: SheetPrint) -> Match {
        let count = min(words.count, other.words.count)
        var best = Match(count: count)
        for turns in 0..<4 {
            guard let match = compared(to: other, turns: turns), match.same > best.same else { continue }
            best = match
        }
        return best
    }

    private func compared(to other: SheetPrint, turns: Int) -> Match? {
        // Erst grob um Vierteldrehungen, dann genau über die gleichen Wörter: Die Ecken sitzen nicht in jedem Bild gleich.
        var move = [CGAffineTransform.identity, CGAffineTransform(0, 1, -1, 0, 1, 0), CGAffineTransform(-1, 0, 0, -1, 1, 1), CGAffineTransform(0, -1, 1, 0, 0, 1)][turns]
        let byText = Dictionary(grouping: other.words, by: \.text)
        for reach in [0.12, 0.06, 0.03] {
            let pairs = words.compactMap { word -> (CGPoint, CGPoint)? in
                let place = word.place.applying(move)
                guard let near = byText[word.text]?.min(by: { $0.place.distance(to: place) < $1.place.distance(to: place) }), near.place.distance(to: place) < reach else { return nil }
                return (word.place, near.place)
            }
            guard pairs.count >= 4, let fitted = CGAffineTransform(pairs) else { return nil }
            move = fitted
        }
        var match = Match(count: min(words.count, other.words.count))
        for word in words {
            let place = word.place.applying(move)
            if byText[word.text]?.contains(where: { $0.place.distance(to: place) < 0.03 }) == true { match.same += 1; continue }
            guard let there = other.words.min(by: { $0.place.distance(to: place) < $1.place.distance(to: place) }) else { continue }
            let gap = there.place.distance(to: place)
            guard gap < 0.012 else { if gap > 0.03, word.isClear, place.isInside { match.alone += 1 }; continue }
            let a = word.text, b = there.text, x = a.digits, y = b.digits
            if x.count >= 2, x.count == y.count, x != y {
                match.different += 1
                if min(word.height, there.height) < 0.017, x.isMisreading(of: y) { match.doubtful += 1 } else { match.numbers += 1 }
            } else if a.differences(to: b) * 3 > max(a.count, b.count) { match.different += 1 } else { match.same += 1 }
        }
        let back = move.inverted()
        for word in other.words where word.isClear {
            let place = word.place.applying(back)
            if place.isInside, !words.contains(where: { $0.place.distance(to: place) < 0.03 }) { match.alone += 1 }
        }
        return match
    }
}

private extension SheetPrint.Word {
    /// Lang genug, um auf jedem Bild gelesen zu werden; kurze und winzige Wörter fehlen öfter.
    var isClear: Bool { text.count >= 4 && height > 0.017 }
}

private extension CGPoint {
    var isInside: Bool { min(x, y) > 0.04 && max(x, y) < 0.96 }
    func distance(to p: CGPoint) -> CGFloat { hypot(x - p.x, y - p.y) }
}

private extension CGAffineTransform {
    init(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) { self.init(a: a, b: b, c: c, d: d, tx: x, ty: y) }

    /// Beste Abbildung der ersten auf die zweiten Punkte; nil, wenn sie auf einer Linie liegen.
    init?(_ pairs: [(CGPoint, CGPoint)]) {
        let n = CGFloat(pairs.count)
        let p = CGPoint(x: pairs.reduce(0) { $0 + $1.0.x } / n, y: pairs.reduce(0) { $0 + $1.0.y } / n)
        let q = CGPoint(x: pairs.reduce(0) { $0 + $1.1.x } / n, y: pairs.reduce(0) { $0 + $1.1.y } / n)
        var xx: CGFloat = 0, xy: CGFloat = 0, yy: CGFloat = 0, ux: CGFloat = 0, uy: CGFloat = 0, vx: CGFloat = 0, vy: CGFloat = 0
        for (from, to) in pairs {
            let x = from.x - p.x, y = from.y - p.y, u = to.x - q.x, v = to.y - q.y
            xx += x * x; xy += x * y; yy += y * y; ux += u * x; uy += u * y; vx += v * x; vy += v * y
        }
        let det = xx * yy - xy * xy
        guard det > 0.000001 * n * n else { return nil }
        let a = (ux * yy - uy * xy) / det, c = (uy * xx - ux * xy) / det, b = (vx * yy - vy * xy) / det, d = (vy * xx - vx * xy) / det
        self.init(a, b, c, d, q.x - a * p.x - c * p.y, q.y - b * p.x - d * p.y)
    }
}

private extension String {
    var digits: String { filter(\.isNumber) }

    /// Auf unscharfen Bildern verwechselt Vision runde Ziffern. Gilt nur für eine einzelne Abweichung bei gleicher Länge.
    func isMisreading(of other: String) -> Bool {
        let pairs = zip(self, other).filter { $0 != $1 }
        return pairs.count == 1 && pairs.allSatisfy { "0235689".contains($0) && "0235689".contains($1) }
    }

    /// Zahl der Zeichen, die sich ändern müssten, um den anderen Text zu erhalten.
    func differences(to other: String) -> Int {
        let a = Array(self), b = Array(other)
        var row = Array(0...b.count)
        for i in a.indices {
            var last = row[0]
            row[0] = i + 1
            for j in b.indices { (last, row[j + 1]) = (row[j + 1], Swift.min(last + (a[i] == b[j] ? 0 : 1), row[j] + 1, row[j + 1] + 1)) }
        }
        return row[b.count]
    }
}

/// Kleines Graubild der entzerrten Seite ohne Licht und Schatten, für Blätter fast ohne Text: Fotos, Zeichnungen, Skizzen.
struct SheetPicture: Codable, Sendable {
    static let side = 64
    var values: [Float]
    /// Wie viel auf dem Blatt zu sehen ist; ein leeres Blatt liegt nahe null.
    var strength: Float

    init?(_ page: CGImage) {
        let n = Self.side, fine = n * 4
        guard let small = ImageTools.resized(page, width: fine, height: fine, gray: true), let data = small.dataProvider?.data as Data? else { return nil }
        // Verhältnis zur örtlichen Papierhelligkeit; so bleiben dünne Striche, Schatten verschwinden.
        var cells = [Float](repeating: 0, count: n * n), light = cells
        for y in 0..<n { for x in 0..<n {
            var sum: Float = 0, top: Float = 0
            for j in 0..<4 { for i in 0..<4 { let v = Float(data[(y * 4 + j) * small.bytesPerRow + x * 4 + i]); sum += v; top = max(top, v) } }
            cells[y * n + x] = sum / 16; light[y * n + x] = top
        } }
        func soft(_ map: [Float], _ r: Int, _ pick: ([Float]) -> Float) -> [Float] {
            (0..<n * n).map { k in
                let x = k % n, y = k / n
                return pick((max(y - r, 0)...min(y + r, n - 1)).flatMap { j in (max(x - r, 0)...min(x + r, n - 1)).map { map[j * n + $0] } })
            }
        }
        let paper = soft(light, 6) { $0.sorted()[$0.count * 9 / 10] }
        let ink = soft(zip(cells, paper).map { 1 - min($0 / max($1, 1), 1) }, 1) { $0.reduce(0, +) / Float($0.count) }
        // Der Rand hängt davon ab, wie genau die Ecken sitzen.
        let inner = (0..<n * n).filter { min($0 % n, $0 / n) >= 3 && max($0 % n, $0 / n) < n - 3 }.map { ink[$0] }, mean = inner.reduce(0, +) / Float(inner.count)
        strength = (inner.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(inner.count)).squareRoot()
        values = ink
    }

    /// Ähnlichkeit von -1 bis 1 bei der besten Vierteldrehung und kleinen Verschiebungen.
    func likeness(to other: SheetPicture) -> Float {
        let n = Self.side, reach = 3
        var best: Float = -1
        for turns in 0..<4 { for dy in -reach...reach { for dx in -reach...reach {
            var sa: Float = 0, sb: Float = 0, saa: Float = 0, sbb: Float = 0, sab: Float = 0, count: Float = 0
            for y in stride(from: 6, to: n - 6, by: 1) { for x in stride(from: 6, to: n - 6, by: 1) {
                let (u, v) = [(x, y), (n - 1 - y, x), (n - 1 - x, n - 1 - y), (y, n - 1 - x)][turns]
                let a = values[y * n + x], b = other.values[(v + dy) * n + u + dx]
                sa += a; sb += b; saa += a * a; sbb += b * b; sab += a * b; count += 1
            } }
            let spread = (saa - sa * sa / count) * (sbb - sb * sb / count)
            if spread > 0 { best = max(best, (sab - sa * sb / count) / spread.squareRoot()) }
        } } }
        return best
    }
}
