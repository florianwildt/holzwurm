import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import simd
import UniformTypeIdentifiers

enum PageColor: String, Codable, CaseIterable, Sendable { case color, blackWhite }

/// Stärke der Komprimierung: Pixel an der langen Kante und JPEG-Qualität.
enum Compression: Int, Codable, CaseIterable, Sendable {
    case small, balanced, sharp
    var maxDimension: CGFloat { [1500, 1900, 2500][rawValue] }
    var quality: CGFloat { [0.28, 0.4, 0.55][rawValue] }
}

enum ImageTools {
    static let context = CIContext(options: [.cacheIntermediates: false])

    /// Liest ein Foto aufrecht und höchstens in der angegebenen Größe.
    static func load(_ url: URL, maxDimension: CGFloat = 4032) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return load(source, maxDimension: maxDimension)
    }

    static func load(_ data: Data, maxDimension: CGFloat = 4032) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return load(source, maxDimension: maxDimension)
    }

    private static func load(_ source: CGImageSource, maxDimension: CGFloat) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: maxDimension,
        ] as CFDictionary)
    }

    static func scaled(_ image: CGImage, maxDimension: CGFloat) -> CGImage {
        let scale = maxDimension / CGFloat(max(image.width, image.height))
        guard scale < 1 else { return image }
        return resized(image, width: Int((CGFloat(image.width) * scale).rounded()), height: Int((CGFloat(image.height) * scale).rounded())) ?? image
    }

    static func resized(_ image: CGImage, width: Int, height: Int, gray: Bool = false) -> CGImage? {
        let space = gray ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!
        let info = gray ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        guard let context = CGContext(data: nil, width: max(width, 1), height: max(height, 1), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    static func rotated(_ image: CGImage, quarterTurns: Int) -> CGImage {
        let turns = ((quarterTurns % 4) + 4) % 4
        guard turns != 0 else { return image }
        let orientation: CGImagePropertyOrientation = [.up, .right, .down, .left][turns]
        let turned = CIImage(cgImage: image).oriented(orientation)
        return context.createCGImage(turned, from: turned.extent) ?? image
    }

    /// Schneidet die Seite aus und entzerrt sie. Fast passende Seiten bekommen das exakte A4-Verhältnis, weil die Perspektive
    /// die Höhe leicht verfälscht.
    static func cropped(_ image: CGImage, to quad: Quad) -> CGImage {
        guard quad != .full, quad.isConvex else { return image }
        guard let result = PageWarp.flattened(image, quad) ?? flat(image, to: quad) else { return image }
        let ratio = CGFloat(max(result.width, result.height)) / CGFloat(max(min(result.width, result.height), 1))
        guard abs(ratio - 2.0.squareRoot()) < 0.11 else { return result }
        let long = max(result.width, result.height), short = Int((Double(long) / 2.0.squareRoot()).rounded())
        return resized(result, width: result.width > result.height ? long : short, height: result.width > result.height ? short : long) ?? result
    }

    private static func flat(_ image: CGImage, to quad: Quad) -> CGImage? {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * width, y: (1 - p.y) * height) }
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = CIImage(cgImage: image)
        filter.topLeft = point(quad.corners[0]); filter.topRight = point(quad.corners[1])
        filter.bottomRight = point(quad.corners[2]); filter.bottomLeft = point(quad.corners[3])
        guard let output = filter.outputImage else { return nil }
        return context.createCGImage(output, from: output.extent.integral)
    }

    /// Hellt Papier auf, entfernt Schatten und schärft Schrift; auf Wunsch ohne Farbe.
    static func enhanced(_ image: CGImage, color: PageColor) -> CGImage {
        var output = CIImage(cgImage: image)
        let extent = output.extent
        let filter = CIFilter.documentEnhancer()
        filter.inputImage = output
        filter.amount = 1
        if let improved = filter.outputImage { output = improved.cropped(to: extent) }
        let neutral = CIFilter.colorCubeWithColorSpace()
        neutral.inputImage = output; neutral.cubeDimension = Float(neutralSize); neutral.cubeData = neutralPaper; neutral.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        if let clean = neutral.outputImage { output = clean.cropped(to: extent) }
        return context.createCGImage(output, from: extent).map { color == .color ? $0 : grayscale($0) } ?? image
    }

    private static let neutralSize = 64
    /// Falten und Schattenreste im weißen Papier verlieren den größten Teil ihres Farbstichs. Die Helligkeit bleibt, damit zart hinterlegte
    /// Tabellen sichtbar sind; kräftigere Farben und alles Dunklere bleiben ganz, wie sie sind.
    private static let neutralPaper: Data = {
        func step(_ x: Float, _ a: Float, _ b: Float) -> Float { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
        var cube: [Float] = []
        cube.reserveCapacity(neutralSize * neutralSize * neutralSize * 4)
        for b in 0..<neutralSize { for g in 0..<neutralSize { for r in 0..<neutralSize {
            let color = SIMD3(Float(r), Float(g), Float(b)) * 255 / Float(neutralSize - 1), low = color.min(), tint = color.max() - low
            let bright = step(low, 185, 215), pale = 1 - step(tint, 10, 24), gray = simd_dot(color, SIMD3(0.3, 0.59, 0.11))
            let result = color + (SIMD3(repeating: gray) - color) * bright * pale * 0.65
            cube += [result.x / 255, result.y / 255, result.z / 255, 1]
        } } }
        return cube.withUnsafeBytes { Data($0) }
    }()

    /// Teilt durch die örtliche Papierhelligkeit. Schatten verschwinden, Papierränder und Schrift bleiben.
    static func evenlyLit(_ image: CGImage) -> CGImage? {
        let source = CIImage(cgImage: image), extent = source.extent, scale: CGFloat = 0.125
        let small = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let paper = CIFilter.morphologyMaximum()
        paper.inputImage = small.clampedToExtent(); paper.radius = 3
        let soft = CIFilter.gaussianBlur()
        soft.inputImage = paper.outputImage; soft.radius = 14
        guard let light = soft.outputImage?.cropped(to: small.extent) else { return nil }
        let divided = CIFilter.divideBlendMode()
        divided.backgroundImage = source
        divided.inputImage = light.transformed(by: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale)).clampedToExtent()
        return divided.outputImage.flatMap { context.createCGImage($0.cropped(to: extent), from: extent) }
    }

    static func grayscale(_ image: CGImage) -> CGImage {
        resized(image, width: image.width, height: image.height, gray: true) ?? image
    }

    static func jpeg(_ image: CGImage, quality: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

/// Füllt umgeknickte Ecken mit der Papierfarbe. Gefüllt wird nur ein klares Dreieck an der Ecke; farbige Balken, Fotos,
/// Tischränder und Schatten auf glattem Papier bleiben unberührt.
enum CornerFill {
    static func filled(_ image: CGImage) -> CGImage {
        let small = ImageTools.scaled(image, maxDimension: 700)
        guard let bitmap = ColorBitmap(small) else { return image }
        let folds = (0..<4).compactMap { bitmap.fold(at: $0) }
        guard !folds.isEmpty else { return image }
        let width = CGFloat(image.width), height = CGFloat(image.height), scale = width / CGFloat(small.width)
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        for fold in folds {
            let x: CGFloat = fold.corner == 1 || fold.corner == 2 ? width : 0, y: CGFloat = fold.corner < 2 ? height : 0
            let dx: CGFloat = x == 0 ? 1 : -1, dy: CGFloat = y == 0 ? 1 : -1
            guard let patch = bitmap.patch(for: fold) else { continue }
            context.interpolationQuality = .high
            context.saveGState()
            context.translateBy(x: x, y: y)
            context.scaleBy(x: dx * scale, y: -dy * scale)
            context.draw(patch, in: CGRect(x: 0, y: -CGFloat(patch.height), width: CGFloat(patch.width), height: CGFloat(patch.height)))
            context.restoreGState()
        }
        return context.makeImage() ?? image
    }
}

private struct ColorBitmap {
    struct Fold { let corner: Int; let across: CGFloat, down: CGFloat }
    let width: Int, height: Int
    private var pixels: [UInt8]

    init?(_ image: CGImage) {
        width = image.width; height = image.height
        pixels = [UInt8](repeating: 0, count: width * height * 4)
        let w = width, h = height
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        // Leicht weichzeichnen, damit Maserung und Glanzstellen im Untergrund keine Löcher in die Fläche reißen.
        let source = pixels
        for y in 0..<h { for x in 0..<w { for channel in 0..<3 {
            var sum = 0
            for dy in -2...2 { for dx in -2...2 { sum += Int(source[(min(max(y + dy, 0), h - 1) * w + min(max(x + dx, 0), w - 1)) * 4 + channel]) } }
            pixels[(y * w + x) * 4 + channel] = UInt8(sum / 25)
        } } }
    }

    /// Pixel von der Ecke aus gezählt: `a` entlang der Breite, `d` entlang der Höhe.
    private func color(_ corner: Int, _ a: Int, _ d: Int) -> (CGFloat, CGFloat, CGFloat) {
        let x = corner == 1 || corner == 2 ? width - 1 - a : a, y = corner < 2 ? d : height - 1 - d
        let i = (y * width + x) * 4
        return (CGFloat(pixels[i]), CGFloat(pixels[i + 1]), CGFloat(pixels[i + 2]))
    }

    func fold(at corner: Int) -> Fold? {
        let size = Int(Double(min(width, height)) * 0.28)
        guard size > 24 else { return nil }
        // Papierfarbe: die helleren Pixel knapp hinter dem untersuchten Bereich.
        var paper: [(CGFloat, CGFloat, CGFloat)] = []
        for a in stride(from: size / 2, to: size * 3 / 2, by: 3) { for d in stride(from: size / 2, to: size * 3 / 2, by: 3) where a + d > size * 5 / 4 { paper.append(color(corner, a, d)) } }
        paper.sort { $0.0 + $0.1 + $0.2 > $1.0 + $1.1 + $1.2 }
        let bright = paper.dropFirst(paper.count / 10).prefix(paper.count * 4 / 10)
        guard !bright.isEmpty else { return nil }
        let count = CGFloat(bright.count)
        let reference = (bright.reduce(0) { $0 + $1.0 } / count, bright.reduce(0) { $0 + $1.1 } / count, bright.reduce(0) { $0 + $1.2 } / count)
        func isBackground(_ a: Int, _ d: Int) -> Bool {
            let c = color(corner, a, d)
            return hypot(hypot(c.0 - reference.0, c.1 - reference.1), c.2 - reference.2) > 45
        }
        // Zusammenhängende Fremdfläche von der Ecke aus.
        var seen = [Bool](repeating: false, count: size * size), queue: [(Int, Int)] = []
        for a in 0..<4 { for d in 0..<4 where isBackground(a, d) { seen[d * size + a] = true; queue.append((a, d)) } }
        guard queue.count >= 10 else { return nil }
        var next = 0
        while next < queue.count {
            let (a, d) = queue[next]; next += 1
            for (na, nd) in [(a + 1, d), (a - 1, d), (a, d + 1), (a, d - 1)] where na >= 0 && nd >= 0 && na < size && nd < size && !seen[nd * size + na] && isBackground(na, nd) {
                seen[nd * size + na] = true; queue.append((na, nd))
            }
        }
        // Knicklinie: Breite der Fremdfläche je Zeile. Schmale Streifen am Rand stammen von ungenauen Ecken und zählen nicht.
        let edge = max(8, size / 14)
        var points: [(d: Double, a: Double)] = []
        for d in 0..<size {
            // Helle Maserung reißt kleine Lücken, die nicht als Ende zählen.
            var a = 0, gap = 0
            for column in 0..<size { if seen[d * size + column] { a = column + 1; gap = 0 } else { gap += 1; if gap > 8 { break } } }
            if a > edge { points.append((Double(d), Double(a))) } else if d > edge { break }
        }
        guard points.count >= 5, points.allSatisfy({ $0.a < Double(size) }) || points.count > edge * 2 else { return nil }
        points.removeAll { $0.a >= Double(size) }
        guard points.count >= 5 else { return nil }
        var slope = 0.0, across = 0.0
        for tolerance in [12.0, 6, 4] {
            let n = Double(points.count), md = points.reduce(0) { $0 + $1.d } / n, ma = points.reduce(0) { $0 + $1.a } / n
            let variance = points.reduce(0) { $0 + ($1.d - md) * ($1.d - md) }
            guard variance > 0 else { return nil }
            slope = points.reduce(0) { $0 + ($1.d - md) * ($1.a - ma) } / variance
            across = ma - slope * md
            let kept = points.filter { abs($0.a - across - slope * $0.d) < tolerance }
            // Eine echte Knicklinie ist gerade.
            guard kept.count * 10 >= points.count * 6, kept.count >= 5 else { return nil }
            points = kept
        }
        guard slope < -0.3, slope > -3.3 else { return nil }
        let down = across / -slope, minimum = Double(max(edge + 4, min(width, height) / 40))
        guard across >= minimum, down >= minimum, across < Double(size), down < Double(size) else { return nil }
        // Dreieck: innen fast ganz Hintergrund, außerhalb fast nichts.
        var inside = 0, insideFilled = 0, outsideFilled = 0
        for d in 0..<size { for a in 0..<size {
            let position = Double(a) / across + Double(d) / down
            if position < 0.85 { inside += 1; if seen[d * size + a] { insideFilled += 1 } } else if position > 1.2, a > edge, d > edge, seen[d * size + a] { outsideFilled += 1 }
        } }
        guard inside > 0, Double(insideFilled) / Double(inside) > 0.8, Double(outsideFilled) / Double(inside) < 0.12 else { return nil }
        let fold = Fold(corner: corner, across: CGFloat(across), down: CGFloat(down))
        return isPaperEdge(fold) ? fold : nil
    }

    /// Am Knick endet das Papier: Die Farbe springt auf wenigen Pixeln. Schatten und Lichtflecken laufen weich aus, und Papier im Schatten
    /// wird dunkler, behält aber seinen Farbton. Im Zweifel bleibt die Ecke, wie sie ist, denn dort kann Schrift stehen.
    private func isPaperEdge(_ fold: Fold) -> Bool {
        let steps = 24
        var jumps = 0, beyond = SIMD3<Double>.zero, paper = SIMD3<Double>.zero
        for i in 0..<steps {
            let t = 0.12 + 0.76 * (CGFloat(i) + 0.5) / CGFloat(steps), inner = nearby(fold, t, -7), outer = nearby(fold, t, 7), change = inner - outer
            if (change * change).sum().squareRoot() > 40 { jumps += 1 }
            beyond += nearby(fold, t, -12); paper += outer
        }
        guard jumps * 4 >= steps * 3 else { return false }
        let ratio = beyond / simd_max(paper, SIMD3(repeating: 1))
        return ratio.max() - ratio.min() > 0.1 || ratio.max() < 0.4
    }

    /// Farbe neben der Knicklinie, `t` läuft auf ihr von der einen zur anderen Seite; `distance` in Pixeln, positiv auf dem Papier.
    private func nearby(_ fold: Fold, _ t: CGFloat, _ distance: CGFloat) -> SIMD3<Double> {
        let length = hypot(fold.across, fold.down), a = fold.across * (1 - t) + fold.down / length * distance, d = fold.down * t + fold.across / length * distance
        let c = color(fold.corner, min(max(Int(a), 0), width - 1), min(max(Int(d), 0), height - 1))
        return SIMD3(Double(c.0), Double(c.1), Double(c.2))
    }

    /// Das fehlende Dreieck in der Farbe des angrenzenden Papiers, mit weichem Übergang. Obere linke Ecke ist die Seitenecke.
    func patch(for fold: Fold) -> CGImage? {
        // Schrift neben dem Knick soll nicht abfärben: helle Hälfte aus einem breiten Streifen.
        let tones = (0...16).map { i -> SIMD3<Double> in
            let t = min(max(CGFloat(i) / 16, 0.04), 0.96)
            let near = stride(from: CGFloat(8), through: 22, by: 2).map { nearby(fold, t, $0) }.sorted { $0.sum() > $1.sum() }.prefix(4)
            return near.reduce(.zero, +) / Double(near.count)
        }
        let soft = (0...16).map { i -> SIMD3<Double> in
            let around = tones[max(i - 2, 0)...min(i + 2, 16)]
            return around.reduce(SIMD3<Double>.zero, +) / Double(around.count)
        }
        let w = min(Int(fold.across) + 14, width), h = min(Int(fold.down) + 14, height), reach = fold.across * fold.down / hypot(fold.across, fold.down)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for d in 0..<h { for a in 0..<w {
            let u = CGFloat(a) / fold.across, v = CGFloat(d) / fold.down, outside = (u + v - 1) * reach
            let alpha = Double(min(max((8 - outside) / 5, 0), 1))
            guard alpha > 0 else { continue }
            let place = Double(v / max(u + v, 0.001)) * 16, k = min(Int(place), 15), tone = soft[k] + (soft[k + 1] - soft[k]) * (place - Double(k)), i = (d * w + a) * 4
            for c in 0..<3 { bytes[i + c] = UInt8(min(max(tone[c] * alpha, 0), 255)) }
            bytes[i + 3] = UInt8(alpha * 255)
        } }
        return bytes.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage() }
    }
}
