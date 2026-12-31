import CoreGraphics
import Foundation

/// Schmale Reste neben dem Blatt, etwa Tischkante, Schattenfuge oder das Blatt darunter, bekommen die Farbe des Papiers daneben.
/// Was weiter ins Blatt reicht oder nur kurz an der Kante liegt, etwa angeschnittene Schrift, ist Inhalt und bleibt.
enum PageEdge {
    static func cleaned(_ image: CGImage) -> CGImage {
        let w = image.width, h = image.height, deepest = min(w, h) * 15 / 1000
        guard deepest > 4, let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = context.data else { return image }
        let row = context.bytesPerRow, bytes = data.bindMemory(to: UInt8.self, capacity: row * h)
        var changed = false
        for side in 0..<4 {
            let length = side < 2 ? h : w
            // Stelle `i` entlang der Kante, `d` Punkte weit im Blatt.
            func offset(_ i: Int, _ d: Int) -> Int {
                switch side {
                case 0: i * row + d * 4
                case 1: i * row + (w - 1 - d) * 4
                case 2: d * row + i * 4
                default: (h - 1 - d) * row + i * 4
                }
            }
            // Papier dahinter: der helle Teil eines Streifens, je Abschnitt der Kante.
            let block = 32, blocks = (length + block - 1) / block
            let papers: [SIMD3<Int>?] = (0..<blocks).map { b in
                var colors: [SIMD3<Int>] = []
                for i in stride(from: b * block, to: min((b + 1) * block, length), by: 4) { for d in stride(from: deepest + 2, to: deepest * 2 + 2, by: 3) {
                    let o = offset(i, d)
                    colors.append(SIMD3(Int(bytes[o]), Int(bytes[o + 1]), Int(bytes[o + 2])))
                } }
                colors.sort { $0.wrappedSum() < $1.wrappedSum() }
                let paper = colors[colors.count * 6 / 10]
                return paper.min() > 200 ? paper : nil
            }
            var depths = [Int](repeating: 0, count: length), deep = [Bool](repeating: false, count: length)
            for i in 0..<length {
                guard let paper = papers[i / block] else { continue }
                func foreign(_ d: Int) -> Bool {
                    let o = offset(i, d)
                    return max(paper.x - Int(bytes[o]), paper.y - Int(bytes[o + 1]), paper.z - Int(bytes[o + 2])) > 36
                }
                guard foreign(0) || foreign(1) || foreign(2) else { continue }
                var last = 0, d = 0
                while d <= deepest, d - last < 4 { if foreign(d) { last = d }; d += 1 }
                if last < deepest - 3 { depths[i] = last + 4 } else { deep[i] = true }
            }
            // Zusammenhängende Stücke: Kurze bleiben, außer an den Ecken. Läuft ein Stück keilförmig tiefer ins Blatt, bleibt der Keil ganz.
            // An den Ecken liegt der Rest der Nachbarkante, er zählt nicht als Keil.
            for i in 0..<length where i < deepest + 4 || i >= length - deepest - 4 { deep[i] = false }
            var start = 0
            while start < length {
                guard depths[start] > 0 || deep[start] else { start += 1; continue }
                var end = start, i = start
                while i < length, i - end <= 6 { if depths[i] > 0 || deep[i] { end = i }; i += 1 }
                if end - start < length / 25, start > 6, end < length - 7 {
                    for i in start...end { depths[i] = 0 }
                } else {
                    for order in [Array(start...end), (start...end).reversed()] {
                        var left = 0
                        for i in order {
                            if deep[i] { left = length / 8 } else if left > 0 { left = depths[i] > 0 && depths[i] <= 7 ? 0 : left - 1; if left > 0 { depths[i] = 0 } }
                        }
                    }
                }
                start = end + 1
            }
            guard depths.contains(where: { $0 > 0 }) else { continue }
            changed = true
            for i in 0..<length {
                // Nachbarn mitnehmen, damit keine Zacken stehen bleiben.
                let depth = depths[max(i - 3, 0)...min(i + 3, length - 1)].max()!
                guard depth > 0, let paper = papers[i / block] else { continue }
                for d in 0..<depth { let o = offset(i, d); bytes[o] = UInt8(paper.x); bytes[o + 1] = UInt8(paper.y); bytes[o + 2] = UInt8(paper.z) }
            }
        }
        return changed ? context.makeImage() ?? image : image
    }
}
