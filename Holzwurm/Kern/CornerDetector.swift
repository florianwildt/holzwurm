import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Vision

/// Sucht die Ecken einer Seite. `quick` läuft live in der Kamera, `thorough` nimmt sich Zeit: mehrere Anläufe, danach
/// wird jede Seitenlinie an der tatsächlichen Papierkante ausgerichtet.
enum CornerDetector {
    struct Finding: Sendable {
        var quad: Quad; var confidence: Float
        /// An der Papierkante ausgerichtet, für den Rahmen in der Kamera.
        var fitted: Quad?
    }

    static func quick(_ buffer: CVPixelBuffer) async -> Finding? {
        guard var finding = await live(ImageRequestHandler(buffer), { CIImage(cvPixelBuffer: buffer) }) else { return nil }
        if let gray = GrayBitmap(buffer, maxDimension: 640) {
            let refined = gray.refined(finding.quad)
            if gray.edgeSupport(refined) >= gray.edgeSupport(finding.quad) { finding.fitted = refined }
        }
        return finding
    }

    static func quick(_ image: CGImage) async -> Finding? {
        await live(ImageRequestHandler(image), { CIImage(cgImage: image) })
    }

    /// Schräg liegende Blätter übersieht Vision oft. Ist der erste Fund unsicher, folgt ein zweiter Blick auf das um 45 Grad gedrehte Bild.
    private static func live(_ handler: ImageRequestHandler, _ picture: () -> CIImage) async -> Finding? {
        let first = await segmentation(handler)
        if let first, first.confidence >= 0.9 { return first }
        guard let second = await turned(picture()), second.confidence > 0.8, second.confidence > (first?.confidence ?? 0) else { return first }
        return second
    }

    private static func turned(_ picture: CIImage) async -> Finding? {
        let w = picture.extent.width, h = picture.extent.height, scale = 720 / max(w, h), half = 0.5.squareRoot(), side = (w + h) * half
        // Um die Mitte drehen; die leeren Ecken setzen den Bildrand fort, damit dort keine falschen Kanten entstehen.
        let turn = CGAffineTransform(translationX: side / 2, y: side / 2).rotated(by: .pi / 4).translatedBy(x: -w / 2, y: -h / 2)
        let image = picture.clampedToExtent().transformed(by: turn.concatenating(CGAffineTransform(scaleX: scale, y: scale)))
        guard let turned = ImageTools.context.createCGImage(image, from: CGRect(x: 0, y: 0, width: side * scale, height: side * scale)),
              let found = await segmentation(ImageRequestHandler(turned)) else { return nil }
        let back = turn.inverted(), corners = found.quad.corners.map { p -> CGPoint in
            let point = CGPoint(x: p.x * side, y: (1 - p.y) * side).applying(back)
            return CGPoint(x: min(max(point.x / w, 0), 1), y: min(max(1 - point.y / h, 0), 1))
        }
        let quad = ordered(corners)
        return quad.isConvex ? Finding(quad: quad, confidence: found.confidence) : nil
    }

    /// Findet den Umriss samt gewölbter Seiten; ohne brauchbare Maske zählt die Suche nach geraden Kanten.
    /// `checksCorners` prüft jede Ecke noch einmal einzeln; die schnelle erste Vorschau verzichtet darauf.
    /// `expectsStack`: Der schnelle Blick deutet auf einen Papierstapel; dann läuft die Texterkennung gleich nebenher mit.
    static func thorough(_ image: CGImage, deep: Bool = false, checksCorners: Bool = true, expectsStack: Bool = false) async -> Quad? {
        let base = ImageTools.scaled(image, maxDimension: 1600)
        let lines = expectsStack ? Task.detached(priority: .userInitiated) { await PrintedLines(in: base) } : nil
        defer { lines?.cancel() }
        let masks = await masks(base)
        if let best = await outlines(base, masks).max(by: { $0.score < $1.score }) {
            let quad = await reconsidered(best.quad, in: base)
            guard checksCorners else { return finished(quad, in: base) }
            if let top = await topSheet(quad, in: base, masks, lines) { return finished(top, in: base) }
            return finished(await cornerChecked(quad, in: base), in: base)
        }
        return await straightEdges(image, deep: deep)
    }

    private static func finished(_ quad: Quad, in base: CGImage) -> Quad {
        PageOutline.withoutDistortion(PageOutline.withoutFalseWaves(EdgeBitmap(base)?.trimmed(quad) ?? quad), aspect: CGFloat(base.width) / CGFloat(base.height))
    }

    /// Löst das oberste Blatt aus einem Stapel heller Blätter; nil, wenn der Umriss schon zu einem einzelnen Blatt passt.
    private static func topSheet(_ quad: Quad, in base: CGImage, _ found: [Mask], _ reading: Task<PrintedLines, Never>?) async -> Quad? {
        guard let edges = EdgeBitmap(base), PageStack.isDoubtful(quad, in: edges) else { return nil }
        let masks = found.map(\.mask), lines = if let reading { await reading.value } else { await PrintedLines(in: base) }
        if let top = PageStack.topSheet(masks, in: edges, lines: lines, insteadOf: quad) { return top }
        // Bei Weiß auf Weiß entscheidet oft das Bildrauschen; in anderer Größe hebt sich das oberste Blatt manchmal doch ab.
        for size: CGFloat in [1450, 1300] {
            if let edges = EdgeBitmap(ImageTools.scaled(base, maxDimension: size)), let top = PageStack.topSheet(masks, in: edges, lines: lines, insteadOf: quad) { return top }
        }
        return nil
    }

    /// Neben hellen Gegenständen, etwa weißen Tasten, rutscht eine Ecke leicht vom Papier ab. Passt sie nach dem Verlängern der Seiten
    /// deutlich besser, entscheidet ein Blick auf das verkleinerte Bild: Nur wenn auch er die neue Ecke findet, gilt sie.
    private static func cornerChecked(_ quad: Quad, in base: CGImage) async -> Quad {
        guard let moved = EdgeBitmap(base)?.straightened(quad), moved.gain >= 0.015 else { return quad }
        let old = quad.corners[moved.corner], new = moved.quad.corners[moved.corner]
        guard hypot(new.x - old.x, new.y - old.y) >= 0.012 else { return quad }
        for size: CGFloat in [1400, 1250, 1100] {
            guard let seen = await outlines(ImageTools.scaled(base, maxDimension: size)).max(by: { $0.score < $1.score })?.quad.corners[moved.corner] else { continue }
            let distance = hypot(seen.x - new.x, seen.y - new.y)
            if distance < 0.01, distance < hypot(seen.x - old.x, seen.y - old.y) / 2 { return moved.quad }
        }
        return quad
    }

    /// Schatten schneiden manchmal Kerben in den Umriss. Hat der Rand einen steilen Absatz, folgen zwei weitere Blicke: ohne Schatten
    /// und verkleinert. Sind sich beide einig und ist ihr Rand glatter, gilt ihr Umriss; echte Knicke im Papier sehen alle gleich.
    private static func reconsidered(_ quad: Quad, in base: CGImage) async -> Quad {
        let step = PageOutline.step(quad)
        guard step >= 0.03, let mask = PageMask(quad),
              let light = await outlines(PageLight.evened(base)).max(by: { $0.score < $1.score })?.quad, PageOutline.step(light) < step - 0.02,
              let lightMask = PageMask(light), lightMask.overlap(mask) < 0.97,
              let small = await outlines(ImageTools.scaled(base, maxDimension: 1100)).max(by: { $0.score < $1.score })?.quad,
              let smallMask = PageMask(small), lightMask.overlap(smallMask) > 0.94 else { return quad }
        return light
    }

    /// Möglicher Umriss mit allem, was für oder gegen ihn spricht.
    private struct Candidate {
        enum Source { case page, object, singleObject, both, edges }
        var quad: Quad
        /// Wie deutlich sich das Blatt ringsum abhebt, wie gut es sein Viereck füllt und wie steil der größte Absatz im Rand ist.
        var support: CGFloat, regularity: CGFloat, step: CGFloat
        var source: Source, isEven: Bool
        var score: CGFloat = 0
        /// Spiegelt, wie oft die Quelle richtig lag.
        var trust: CGFloat { switch source { case .page: 0.1; case .object, .both: 0.25; case .singleObject, .edges: -0.4 } }
        var stepPenalty: CGFloat { 1.5 * max(step - 0.05, 0) }
    }

    private static func outlines(_ base: CGImage, _ known: [Mask]? = nil) async -> [Candidate] {
        var candidates = await outlines(base, known, isEven: false)
        // Unsicher: Schattenkanten sehen dann oft wie Papierränder aus. Ein zweiter Blick auf das gleichmäßig ausgeleuchtete Bild hilft.
        if (candidates.map(\.score).max() ?? 0) < 1.5, let even = ImageTools.evenlyLit(base) {
            let all = candidates + (await outlines(even, nil, isEven: true))
            guard let edges = EdgeBitmap(even) else { return all }
            let largest = all.map(\.quad.area).max() ?? 1
            candidates = all.map { candidate in
                var candidate = candidate
                candidate.support = edges.fitted(candidate.quad)?.support ?? 0
                // Im Zweifel lieber etwas mehr Rand als abgeschnittene Schrift.
                candidate.score = candidate.support + candidate.regularity - candidate.stepPenalty + candidate.trust + 0.1 * candidate.quad.area / largest - (candidate.isEven ? 0.07 : 0)
                return candidate
            }
        }
        return candidates
    }

    /// Masken der Gegenstände im Vordergrund. Die neue Vision-Schnittstelle bricht zeitweise bei jedem Bild ab, dann springt
    /// die ältere ein; ohne diese Masken wird die Erkennung deutlich schlechter.
    private static func foregrounds(_ base: CGImage, _ handler: ImageRequestHandler) async -> [(mask: PageMask, source: Candidate.Source)] {
        func masks(_ instances: IndexSet, _ scaled: (IndexSet) throws -> CVPixelBuffer) -> [(mask: PageMask, source: Candidate.Source)] {
            func mask(_ instances: IndexSet) -> PageMask? {
                guard let buffer = try? scaled(instances) else { return nil }
                let picture = CIImage(cvPixelBuffer: buffer)
                return ImageTools.context.createCGImage(picture, from: picture.extent).flatMap { PageMask($0) }
            }
            let all = mask(instances).map { [(mask: $0, source: Candidate.Source.object)] } ?? []
            return all + (instances.count > 1 ? instances.prefix(4).compactMap { i in mask([i]).map { (mask: $0, source: .singleObject) } } : [])
        }
        do {
            guard let found = try await handler.perform(GenerateForegroundInstanceMaskRequest()) else { return [] }
            return masks(found.allInstances) { try found.generateScaledMask(for: $0, scaledToImageFrom: handler) }
        } catch {
            let request = VNGenerateForegroundInstanceMaskRequest(), older = VNImageRequestHandler(cgImage: base)
            guard (try? older.perform([request])) != nil, let found = request.results?.first else { return [] }
            return masks(found.allInstances) { try found.generateScaledMaskForImage(forInstances: $0, from: older) }
        }
    }

    private typealias Mask = (mask: PageMask, source: Candidate.Source)

    private static func masks(_ base: CGImage) async -> [Mask] {
        let handler = ImageRequestHandler(base), page = await DocumentVision.shared.page(handler, withMask: true)?.mask
        return [page].compactMap { $0.map { ($0, .page) } } + (await foregrounds(base, handler))
    }

    private static func outlines(_ base: CGImage, _ known: [Mask]?, isEven: Bool) async -> [Candidate] {
        guard let edges = EdgeBitmap(base) else { return [] }
        let aspect = CGFloat(base.width) / CGFloat(base.height)
        var masks = if let known { known } else { await masks(base) }
        if masks.count > 1, masks[0].source == .page, masks[0].mask.overlap(masks[1].mask) < 0.985, let both = masks[0].mask.intersection(masks[1].mask) { masks.append((both, .both)) }
        var candidates = masks.compactMap { entry -> Candidate? in
            guard var found = PageOutline.quad(from: entry.mask, aspect: aspect) else { return nil }
            var fit = edges.fitted(found.quad)
            // Läuft ein Kabel oder eine Tischfuge in eine Ecke, rutscht sie an deren Ende. So dünne Anhängsel sind kein Papier.
            // Gröber wird nur gereinigt, wenn feiner nichts ändert.
            for radius in [3, 5] {
                guard let bare = PageMask(cleaned: entry.mask.inside, radius: radius), let other = PageOutline.quad(from: bare, aspect: aspect), other.quad.distance(to: found.quad) >= 0.015,
                      let bareFit = edges.fitted(other.quad), bareFit.quad.distance(to: fit?.quad ?? found.quad) >= 0.015,
                      bareFit.support + 0.5 * other.regularity > (fit?.support ?? 0) + 0.5 * found.regularity - 0.01,
                      // Ein so breites Anhängsel hat Fläche. Fehlt sie, ist nur die Eckensuche an einer umgeknickten Ecke gesprungen.
                      radius == 3 || CGFloat(entry.mask.count - bare.count) > CGFloat(radius * PageMask.size) * other.quad.distance(to: found.quad) else { continue }
                (found, fit) = (other, bareFit)
                break
            }
            let quad = fit?.quad ?? found.quad
            var candidate = Candidate(quad: quad, support: fit?.support ?? 0, regularity: found.regularity, step: PageOutline.step(quad), source: entry.source, isEven: isEven)
            candidate.score = candidate.support + 0.5 * candidate.regularity - candidate.stepPenalty + candidate.trust
            return candidate
        }
        // Gerade Kanten nur, wenn die Masken nichts Überzeugendes liefern.
        if (candidates.map(\.score).max() ?? 0) < 1.1 {
            for quad in await rectangles(base) {
                guard quad.isConvex, let fit = edges.fitted(quad) else { continue }
                candidates.append(Candidate(quad: fit.quad, support: fit.support, regularity: 0, step: PageOutline.step(fit.quad), source: .edges, isEven: isEven, score: fit.support - 0.4))
            }
        }
        return candidates
    }

    /// `deep` prüft zusätzlich Farbauszüge und stärkere Kontraste in höherer Auflösung, für den Knopf „Ecken erkennen“.
    private static func straightEdges(_ image: CGImage, deep: Bool) async -> Quad? {
        let base = ImageTools.scaled(image, maxDimension: deep ? 2600 : 1600)
        guard let gray = GrayBitmap(base) else { return nil }
        var candidates: [(quad: Quad, bonus: CGFloat)] = []

        if let found = await quick(base) { candidates.append((found.quad, 0.35)) }
        for contrast: Float in deep ? [1.3, 1.6, 2, 2.4, 3.2] : [1.6, 2.4] {
            if let harder = contrasted(base, contrast), let found = await quick(harder) { candidates.append((found.quad, 0.25)) }
        }
        if deep {
            // Papier und Untergrund unterscheiden sich oft nur in einem Farbkanal, etwa Weiß auf hellem Holz.
            for channel in 0..<3 {
                guard let single = singleChannel(base, channel) else { continue }
                if let found = await quick(single) { candidates.append((found.quad, 0.25)) }
                candidates += await rectangles(single).map { ($0, 0) }
            }
            for candidate in candidates.dropFirst().prefix(6) { if let closer = await closeUp(base, around: candidate.quad) { candidates.append((closer, 0.3)) } }
        }
        // Zweiter Blick aus der Nähe: Kleine Belege füllen dann das Bild und werden genauer getroffen.
        if let first = candidates.first?.quad, let closer = await closeUp(base, around: first) { candidates.append((closer, 0.35)) }
        candidates += await rectangles(base).map { ($0, 0) }

        // Bei großen Knicken liegt die erkannte Ecke auf der Knickkante. Verlängerte Seitenlinien treffen die echte Ecke.
        for candidate in candidates where candidate.bonus > 0 && candidate.quad.isConvex {
            for corner in 0..<4 { if let extended = gray.extended(candidate.quad, past: corner) { candidates.append((extended, candidate.bonus)) } }
        }

        var best: (quad: Quad, score: CGFloat)?
        for candidate in candidates where candidate.quad.isConvex && candidate.quad.area > 0.03 {
            let refined = gray.refined(candidate.quad)
            let agreeing = candidates.filter { $0.quad.distance(to: candidate.quad) < 0.04 }.count
            let score = gray.edgeSupport(refined) + candidate.bonus + 0.08 * CGFloat(min(agreeing, 4)) + 0.3 * refined.area.squareRoot()
            if best == nil || score > best!.score { best = (refined, score) }
        }
        guard let best, gray.edgeSupport(best.quad) > 0.3 || candidates.contains(where: { $0.bonus > 0 && $0.quad.distance(to: best.quad) < 0.05 }) else { return nil }
        return best.quad
    }

    private static func segmentation(_ handler: ImageRequestHandler) async -> Finding? {
        guard let page = await DocumentVision.shared.page(handler)?.page, page.confidence >= 0.6 else { return nil }
        let quad = quad(of: page)
        // Auch schmale Quittungen zulassen; nur Winziges ist sicher kein Dokument.
        guard quad.isConvex, quad.area > 0.03 else { return nil }
        return Finding(quad: quad, confidence: page.confidence)
    }

    private static func rectangles(_ image: CGImage) async -> [Quad] {
        var request = DetectRectanglesRequest()
        request.minimumAspectRatio = 0.12
        request.maximumAspectRatio = 1
        request.quadratureToleranceDegrees = 35
        request.minimumSize = 0.2
        request.maximumObservations = 6
        return ((try? await ImageRequestHandler(image).perform(request)) ?? []).map(quad(of:))
    }

    private static func closeUp(_ image: CGImage, around quad: Quad) async -> Quad? {
        let xs = quad.corners.map(\.x), ys = quad.corners.map(\.y)
        let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        let region = box.insetBy(dx: -box.width * 0.12, dy: -box.height * 0.12).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard region.width * region.height < 0.85 else { return nil }
        let pixels = CGRect(x: region.minX * CGFloat(image.width), y: region.minY * CGFloat(image.height),
                            width: region.width * CGFloat(image.width), height: region.height * CGFloat(image.height)).integral
        guard let part = image.cropping(to: pixels), let found = await quick(part) else { return nil }
        return Quad(corners: found.quad.corners.map {
            CGPoint(x: (pixels.minX + $0.x * pixels.width) / CGFloat(image.width), y: (pixels.minY + $0.y * pixels.height) / CGFloat(image.height))
        })
    }

    private static func contrasted(_ image: CGImage, _ amount: Float) -> CGImage? {
        let filter = CIFilter.colorControls()
        filter.inputImage = CIImage(cgImage: image)
        filter.contrast = amount
        guard let output = filter.outputImage else { return nil }
        return ImageTools.context.createCGImage(output, from: output.extent)
    }

    private static func singleChannel(_ image: CGImage, _ channel: Int) -> CGImage? {
        let vector = CIVector(x: channel == 0 ? 1 : 0, y: channel == 1 ? 1 : 0, z: channel == 2 ? 1 : 0, w: 0)
        let output = CIImage(cgImage: image).applyingFilter("CIColorMatrix", parameters: ["inputRVector": vector, "inputGVector": vector, "inputBVector": vector])
        return ImageTools.context.createCGImage(output, from: output.extent)
    }

    /// Vision zählt von unten links und ordnet die Ecken nach der erkannten Lage; hier zählt die Lage im Bild.
    private static func quad(of observation: some QuadrilateralProviding) -> Quad {
        let points = [observation.topLeft, observation.topRight, observation.bottomRight, observation.bottomLeft]
            .map { CGPoint(x: min(max($0.x, 0), 1), y: min(max(1 - $0.y, 0), 1)) }
        return ordered(points)
    }

    /// Bringt vier Punkte in die Reihenfolge oben links, oben rechts, unten rechts, unten links.
    static func ordered(_ points: [CGPoint]) -> Quad {
        let center = CGPoint(x: points.reduce(0) { $0 + $1.x } / 4, y: points.reduce(0) { $0 + $1.y } / 4)
        let around = points.sorted { atan2($0.y - center.y, $0.x - center.x) < atan2($1.y - center.y, $1.x - center.x) }
        let start = around.indices.min { around[$0].x + around[$0].y < around[$1].x + around[$1].y } ?? 0
        return Quad(corners: (0..<4).map { around[(start + $0) % 4] })
    }
}

/// Helligkeitswerte eines Bildes zum Abtasten von Papierkanten.
struct GrayBitmap {
    let width: Int, height: Int
    private let pixels: [UInt8]

    init?(_ image: CGImage) {
        width = image.width; height = image.height
        var data = [UInt8](repeating: 0, count: width * height)
        let drawn = data.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        pixels = data
    }

    /// Verkleinerte Helligkeit eines Kamerabilds; nil, wenn es keine eigene Helligkeitsebene hat.
    init?(_ buffer: CVPixelBuffer, maxDimension: Int) {
        guard CVPixelBufferGetPlaneCount(buffer) == 2, CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard [kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange].contains(CVPixelBufferGetPixelFormatType(buffer)),
              let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let fullWidth = CVPixelBufferGetWidthOfPlane(buffer, 0), fullHeight = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let row = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0), step = max((max(fullWidth, fullHeight) + maxDimension - 1) / maxDimension, 1)
        let width = fullWidth / step, height = fullHeight / step
        guard width > 0, height > 0 else { return nil }
        var data = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height { for x in 0..<width { data[y * width + x] = base[(y * step + step / 2) * row + x * step + step / 2] } }
        self.width = width; self.height = height
        pixels = data
    }

    private func value(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
        CGFloat(pixels[min(max(Int(y), 0), height - 1) * width + min(max(Int(x), 0), width - 1)])
    }

    /// Helligkeit an einer Stelle zwischen 0 und 1.
    func value(at p: CGPoint) -> CGFloat { value(p.x * CGFloat(width), p.y * CGFloat(height)) }

    private struct Side {
        let start: CGPoint, direction: CGPoint, normal: CGPoint, length: CGFloat
        func point(_ t: CGFloat, _ offset: CGFloat) -> CGPoint {
            CGPoint(x: start.x + direction.x * t * length + normal.x * offset, y: start.y + direction.y * t * length + normal.y * offset)
        }
    }

    private func side(_ quad: Quad, _ index: Int) -> Side {
        let a = CGPoint(x: quad.corners[index].x * CGFloat(width), y: quad.corners[index].y * CGFloat(height))
        let b = CGPoint(x: quad.corners[(index + 1) % 4].x * CGFloat(width), y: quad.corners[(index + 1) % 4].y * CGFloat(height))
        let length = max(hypot(b.x - a.x, b.y - a.y), 1)
        let direction = CGPoint(x: (b.x - a.x) / length, y: (b.y - a.y) / length)
        return Side(start: a, direction: direction, normal: CGPoint(x: direction.y, y: -direction.x), length: length)
    }

    /// Helligkeitssprung quer zur Linie, gemittelt über einige Pixel auf beiden Seiten.
    private func step(_ side: Side, _ t: CGFloat, _ offset: CGFloat) -> CGFloat {
        var difference: CGFloat = 0
        for distance: CGFloat in [1.5, 3, 4.5] {
            let outer = side.point(t, offset + distance), inner = side.point(t, offset - distance)
            difference += value(inner.x, inner.y) - value(outer.x, outer.y)
        }
        return abs(difference) / 3
    }

    /// Anteil der Seitenlinien, der auf einer sichtbaren Kante liegt.
    func edgeSupport(_ quad: Quad) -> CGFloat {
        var weakest: CGFloat = 1, total: CGFloat = 0
        for index in 0..<4 {
            let side = side(quad, index)
            let hits = (0..<40).filter { i in
                let t = 0.08 + 0.84 * CGFloat(i) / 39
                return [-2, 0, 2].contains { step(side, t, $0) > 12 }
            }.count
            let share = CGFloat(hits) / 40
            weakest = min(weakest, share); total += share
        }
        return (total / 4 + weakest) / 2
    }

    /// Schiebt jede Seitenlinie auf die nächstgelegene Papierkante und schneidet die Linien neu. Weil Geraden statt Ecken
    /// gesucht werden, stimmt das Ergebnis auch bei umgeknickten Ecken.
    func refined(_ quad: Quad) -> Quad {
        let reach = CGFloat(max(width, height)) * 0.02
        let lines = (0..<4).map { line(quad, $0, from: 0.1, to: 0.9, reach: reach) ?? ends(quad, $0) }
        guard let result = self.quad(lines) else { return quad }
        return result.isConvex && result.distance(to: quad) < 0.08 ? result : quad
    }

    /// Verlängert die beiden Seiten an einer Ecke anhand ihres von der Ecke abgewandten Teils; nil, wenn das nichts ändert.
    func extended(_ quad: Quad, past corner: Int) -> Quad? {
        let reach = CGFloat(max(width, height)) * 0.035, before = (corner + 3) % 4
        guard let incoming = line(quad, before, from: 0.04, to: 0.4, reach: reach), let outgoing = line(quad, corner, from: 0.6, to: 0.96, reach: reach) else { return nil }
        let lines = (0..<4).map { $0 == before ? incoming : $0 == corner ? outgoing : ends(quad, $0) }
        guard let result = self.quad(lines), result.isConvex, result.area > quad.area * 1.004, result.distance(to: quad) < 0.3 else { return nil }
        return result
    }

    private func ends(_ quad: Quad, _ index: Int) -> (CGPoint, CGPoint) {
        let side = side(quad, index)
        return (side.point(0, 0), side.point(1, 0))
    }

    private func quad(_ lines: [(CGPoint, CGPoint)]) -> Quad? {
        let corners = (0..<4).compactMap { intersection(lines[($0 + 3) % 4], lines[$0]) }
        guard corners.count == 4 else { return nil }
        return Quad(corners: corners.map { CGPoint(x: min(max($0.x / CGFloat(width), 0), 1), y: min(max($0.y / CGFloat(height), 0), 1)) })
    }

    /// Ausgleichsgerade durch die stärksten Kanten entlang eines Teils der Seite.
    private func line(_ quad: Quad, _ index: Int, from first: CGFloat, to last: CGFloat, reach: CGFloat) -> (CGPoint, CGPoint)? {
        let side = side(quad, index)
        var samples: [(t: CGFloat, offset: CGFloat, weight: CGFloat)] = []
        for i in 0..<70 {
            let t = first + (last - first) * CGFloat(i) / 69
            var best: (offset: CGFloat, strength: CGFloat) = (0, 0), offset = -reach
            while offset <= reach {
                let strength = step(side, t, offset) * (1 - 0.45 * abs(offset) / reach)
                if strength > best.strength { best = (offset, strength) }
                offset += 1
            }
            if best.strength > 10 { samples.append((t, best.offset, min(best.strength, 60))) }
        }
        return fitted(samples, side: side, reach: reach)
    }

    /// Ausgleichsgerade, die Ausreißer (Schrift, Schatten, Knicke) nach und nach ausblendet.
    private func fitted(_ samples: [(t: CGFloat, offset: CGFloat, weight: CGFloat)], side: Side, reach: CGFloat) -> (CGPoint, CGPoint)? {
        guard samples.count >= 24 else { return nil }
        let median = samples.map(\.offset).sorted()[samples.count / 2]
        var a = median, b: CGFloat = 0, tolerance = reach * 0.6
        for _ in 0..<12 {
            var sw: CGFloat = 0, st: CGFloat = 0, so: CGFloat = 0, stt: CGFloat = 0, sto: CGFloat = 0
            for sample in samples {
                let residual = abs(sample.offset - (a + b * sample.t)) / tolerance
                guard residual < 1 else { continue }
                let weight = sample.weight * pow(1 - residual * residual, 2)
                sw += weight; st += weight * sample.t; so += weight * sample.offset
                stt += weight * sample.t * sample.t; sto += weight * sample.t * sample.offset
            }
            let determinant = sw * stt - st * st
            guard sw > 0, abs(determinant) > 0.0001 else { return nil }
            b = (sw * sto - st * so) / determinant
            a = (so - b * st) / sw
            tolerance = max(tolerance * 0.75, 3)
        }
        let inliers = samples.filter { abs($0.offset - (a + b * $0.t)) < 4 }.count
        guard inliers >= 20 else { return nil }
        return (side.point(0, a), side.point(1, a + b))
    }

    private func intersection(_ first: (CGPoint, CGPoint), _ second: (CGPoint, CGPoint)) -> CGPoint? {
        let r = CGPoint(x: first.1.x - first.0.x, y: first.1.y - first.0.y), s = CGPoint(x: second.1.x - second.0.x, y: second.1.y - second.0.y)
        let cross = r.x * s.y - r.y * s.x
        guard abs(cross) > 0.001 else { return nil }
        let t = ((second.0.x - first.0.x) * s.y - (second.0.y - first.0.y) * s.x) / cross
        return CGPoint(x: first.0.x + t * r.x, y: first.0.y + t * r.y)
    }
}

/// Vision verwendet den Speicher der Umrissmaske für das nächste Bild wieder. Liefe die Kamera gleichzeitig weiter, gehörte die
/// Maske zum falschen Bild; deshalb läuft immer nur eine Dokumenterkennung, und die Maske wird vorher kopiert.
private actor DocumentVision {
    static let shared = DocumentVision()
    private var isBusy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func page(_ handler: ImageRequestHandler, withMask: Bool = false) async -> (page: DetectedDocumentObservation, mask: PageMask?)? {
        #if targetEnvironment(simulator)
        // Der Simulator liefert zu jedem Bild dieselbe falsche Maske; dort zählen nur gerade Kanten.
        return nil
        #else
        if isBusy { await withCheckedContinuation { waiting.append($0) } } else { isBusy = true }
        defer { if waiting.isEmpty { isBusy = false } else { waiting.removeFirst().resume() } }
        guard let page = try? await handler.perform(DetectDocumentSegmentationRequest()) else { return nil }
        return (page, withMask ? (try? page.globalSegmentationMask.cgImage).flatMap { PageMask($0) } : nil)
        #endif
    }
}
