import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// Entfernt Schatten: Schätzt, wie hell das Papier an jeder Stelle beleuchtet ist, und teilt das Bild dadurch.
/// Fotos und überwiegend dunkle Seiten bleiben unberührt.
enum PageLight {
    static func evened(_ image: CGImage) -> CGImage {
        let scale = 256 / CGFloat(max(image.width, image.height))
        guard scale < 1, let small = ImageTools.resized(image, width: Int(CGFloat(image.width) * scale), height: Int(CGFloat(image.height) * scale)),
              let light = light(of: small) else { return image }
        let source = CIImage(cgImage: image), extent = source.extent
        let map = CIImage(bitmapData: light.withUnsafeBytes { Data($0) }, bytesPerRow: small.width * 16, size: CGSize(width: small.width, height: small.height), format: .RGBAf, colorSpace: nil)
        let divided = CIFilter.divideBlendMode()
        divided.backgroundImage = source
        divided.inputImage = map.clampedToExtent().transformed(by: CGAffineTransform(scaleX: extent.width / CGFloat(small.width), y: extent.height / CGFloat(small.height)))
        return divided.outputImage.flatMap { ImageTools.context.createCGImage($0.cropped(to: extent), from: extent) } ?? image
    }

    private static let linear: [Float] = (0...255).map { let v = Float($0) / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }

    /// Papierhelligkeit je Bildpunkt, linear, RGBA. Nil, wenn die Seite überwiegend dunkel ist.
    private static func light(of image: CGImage) -> [Float]? {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data), image.bitsPerPixel == 32 else { return nil }
        let w = image.width, h = image.height, n = w * h
        guard w > 20, h > 20 else { return nil }
        var channels = (0..<3).map { c in (0..<n).map { linear[Int(bytes[$0 / w * image.bytesPerRow + $0 % w * 4 + c])] } }
        let gray = (0..<n).map { 0.3 * channels[0][$0] + 0.59 * channels[1][$0] + 0.11 * channels[2][$0] }
        // Hellster Wert der Umgebung, danach zurück auf die ursprüngliche Ausdehnung: Schrift verschwindet, Schattenränder bleiben.
        func paper(_ plane: [Float]) -> [Float] { spread(spread(plane, w, h, 4, max), w, h, 4, min) }
        let glow = paper(gray)
        let reference = glow.sorted()[n * 9 / 10]
        guard reference > 0.08, glow.filter({ $0 > reference * 0.55 }).count > n * 35 / 100 else { return nil }

        // Im Schatten liegt überwiegend glattes Papier, in Fotos wechselt die Helligkeit ständig.
        let plain = blurred((0..<n).map { gray[$0] > glow[$0] * 0.72 ? 1 : 0 }, w, h, 9)
        let seeds = (0..<n).map { glow[$0] < reference * 0.55 && plain[$0] < 0.62 ? Float(1) : 0 }
        // Lücken schließen: Glatte Stellen mitten im Foto gehören dazu.
        let closed = spread(spread(seeds, w, h, 26, max), w, h, 18, min)
        let restless = (0..<n).map { closed[$0] > 0 && (glow[$0] < reference * 0.6 || seeds[$0] > 0) ? Float(1) : 0 }
        let known = restless.map { 1 - $0 }, share = blurred(known, w, h, 24)
        for c in 0..<3 { channels[c] = paper(channels[c]) }
        let tone = channels.map { $0.sorted()[n * 9 / 10] }
        // Farbiges Papier behält seine Farbe.
        if tone.min()! < tone.max()! * 0.45 { channels = [glow, glow, glow] }
        if restless.contains(1) {
            // Unter Fotos gilt die Beleuchtung des Papiers ringsum.
            for c in 0..<3 {
                let around = blurred(zip(channels[c], known).map { $0 * $1 }, w, h, 24), top = channels[c].sorted()[n * 9 / 10]
                for i in 0..<n where restless[i] > 0 { channels[c][i] = share[i] > 0.02 ? around[i] / share[i] : top }
            }
        }
        for c in 0..<3 { channels[c] = blurred(blurred(channels[c], w, h, 1), w, h, 1) }
        var result = [Float](repeating: 1, count: n * 4)
        for i in 0..<n { for c in 0..<3 { result[i * 4 + c] = min(max(channels[c][i], reference * 0.08), 1) } }
        return result
    }

    /// Größter oder kleinster Wert im Umkreis; verdoppelte Schrittweiten halten große Umkreise schnell.
    private static func spread(_ plane: [Float], _ w: Int, _ h: Int, _ radius: Int, _ pick: (Float, Float) -> Float) -> [Float] {
        var result = plane, left = radius, step = 1
        while left > 0 {
            let r = min(step, left)
            left -= r; step *= 2
            var across = result
            for y in 0..<h { let row = y * w; for x in 0..<w { across[row + x] = pick(result[row + x], pick(result[row + max(x - r, 0)], result[row + min(x + r, w - 1)])) } }
            for y in 0..<h { let up = max(y - r, 0) * w, down = min(y + r, h - 1) * w, row = y * w; for x in 0..<w { result[row + x] = pick(across[row + x], pick(across[up + x], across[down + x])) } }
        }
        return result
    }

    private static func blurred(_ plane: [Float], _ w: Int, _ h: Int, _ radius: Int) -> [Float] {
        var across = plane, down = plane
        for y in 0..<h {
            var sums = [Float](repeating: 0, count: w + 1)
            for x in 0..<w { sums[x + 1] = sums[x] + plane[y * w + x] }
            for x in 0..<w { let a = max(x - radius, 0), b = min(x + radius + 1, w); across[y * w + x] = (sums[b] - sums[a]) / Float(b - a) }
        }
        for x in 0..<w {
            var sums = [Float](repeating: 0, count: h + 1)
            for y in 0..<h { sums[y + 1] = sums[y] + across[y * w + x] }
            for y in 0..<h { let a = max(y - radius, 0), b = min(y + radius + 1, h); down[y * w + x] = (sums[b] - sums[a]) / Float(b - a) }
        }
        return down
    }
}
