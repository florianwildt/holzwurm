import CoreGraphics
import CoreImage
import Vision

/// Rahmen für Seiten, bei denen der schnelle Blick der Kamera nicht genügt, etwa Papierstapel und umgeknickte Ecken. Die genaue
/// Erkennung läuft einmal im Hintergrund; ihr Ergebnis wandert danach mit dem Bild mit, bis sich die Szene ändert.
actor LiveOutline {
    enum Result: Sendable {
        case found(CornerDetector.Finding?)
        /// Der schnelle Fund ist fragwürdig und der genaue Blick läuft noch. Kein Rahmen ist besser als ein falscher.
        case checking
    }

    private var known: (picture: CGImage, quad: Quad, since: ContinuousClock.Instant)?
    private var look: Task<Void, Never>?
    private var lost = 0, round = 0
    private var waiting: ContinuousClock.Instant?
    /// Winziges Graubild davor; daran zeigt sich, ob gerade ein Blatt hingelegt oder die Kamera geschwenkt wird.
    private var last: [UInt8] = []

    func reset() { look?.cancel(); look = nil; known = nil; waiting = nil; last = []; lost = 0; round += 1 }

    /// `quarterTurns`: Drehung im Uhrzeigersinn, mit der das Kamerabild aufrecht steht. So urteilt der genaue Blick wie später beim Foto.
    func update(_ finding: CornerDetector.Finding?, in picture: CIImage, quarterTurns: Int = 0) -> Result {
        let size = picture.extent.size
        if let known {
            if let small = Self.rendered(picture, 480), let quad = Self.follow(known.quad, from: known.picture, to: small) {
                lost = 0; waiting = nil
                // Ein neues Blatt fast genau auf dem alten sieht im kleinen Bild ähnlich aus; deshalb ab und zu neu hinsehen.
                if ContinuousClock.now - known.since > .seconds(4) { startLook(picture, quarterTurns) }
                return .found(CornerDetector.Finding(quad: quad, confidence: 1))
            }
            lost += 1
            // Ein einzelnes verwackeltes Bild beendet das Mitführen nicht.
            if lost < 3 { return .checking }
            self.known = nil
        }
        // Bis der genaue Blick fertig ist, zählt auch ein scheinbar klarer Fund dazwischen nicht.
        if look == nil {
            guard let finding, finding.confidence < 0.9 || PageStack.isDoubtful(finding.quad, width: size.width, height: size.height) else { waiting = nil; return .found(finding) }
        }
        let start = waiting ?? .now
        waiting = start
        // Ein Blick auf ein bewegtes Bild ist nach zwei Sekunden Rechnen wertlos; zittert die Kamera länger, beginnt er trotzdem.
        if look == nil, isCalm(picture) || ContinuousClock.now - start > .seconds(1) {
            startLook(picture, quarterTurns, expectsStack: finding.map { PageStack.isDoubtful($0.quad, width: size.width, height: size.height) } ?? false)
        }
        // Findet auch der genaue Blick nichts oder ist die Kamera lange unruhig, zählt wieder der schnelle Fund.
        return ContinuousClock.now - start < .seconds(6) ? .checking : .found(finding)
    }

    private func startLook(_ picture: CIImage, _ quarterTurns: Int, expectsStack: Bool = false) {
        guard look == nil, let small = Self.rendered(picture, 480), let base = Self.rendered(picture, 1600) else { return }
        let round = round
        look = Task.detached(priority: .userInitiated) { [weak self] in
            let quad = await CornerDetector.thorough(ImageTools.rotated(base, quarterTurns: quarterTurns), expectsStack: expectsStack)?.rotated(-quarterTurns)
            await self?.finish(quad, small, round)
        }
    }

    private func isCalm(_ picture: CIImage) -> Bool {
        guard let small = Self.rendered(picture, 96), let tiny = ImageTools.resized(small, width: 48, height: 48, gray: true), let data = tiny.dataProvider?.data as Data? else { return true }
        let now = (0..<48).flatMap { data[($0 * tiny.bytesPerRow)..<($0 * tiny.bytesPerRow + 48)] }, old = last
        last = now
        guard old.count == now.count else { return false }
        return zip(old, now).count { abs(Int($0) - Int($1)) > 24 } < now.count / 16
    }

    private func finish(_ quad: Quad?, _ picture: CGImage, _ round: Int) {
        guard round == self.round else { return }
        look = nil; lost = 0
        known = quad.map { (picture, $0.straight, .now) }
    }

    private static func rendered(_ picture: CIImage, _ maxDimension: CGFloat) -> CGImage? {
        let scale = min(maxDimension / max(picture.extent.width, picture.extent.height), 1)
        let small = picture.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return ImageTools.context.createCGImage(small, from: small.extent.integral)
    }

    /// Überträgt die Ecken über die Bewegung zwischen beiden Bildern; nil, wenn auf dem Blatt danach nicht mehr dasselbe zu sehen ist.
    static func follow(_ quad: Quad, from old: CGImage, to new: CGImage) -> Quad? {
        guard old.width == new.width, old.height == new.height else { return nil }
        let request = VNHomographicImageRegistrationRequest(targetedCGImage: new)
        guard (try? VNImageRequestHandler(cgImage: old).perform([request])) != nil, let found = request.results?.first?.warpTransform else { return nil }
        let w = CGFloat(old.width), h = CGFloat(old.height), warp = found.inverse
        // Vision rechnet in Pixeln und von unten.
        func move(_ p: CGPoint) -> CGPoint {
            let v = warp * SIMD3<Float>(Float(p.x * w), Float((1 - p.y) * h), 1)
            return CGPoint(x: CGFloat(v.x / v.z) / w, y: 1 - CGFloat(v.y / v.z) / h)
        }
        let moved = Quad(corners: quad.corners.map(move))
        guard moved.isConvex, moved.area > quad.area * 0.4, moved.area < quad.area * 2.5, let a = GrayBitmap(old), let b = GrayBitmap(new) else { return nil }
        // Vergleich auf dem Blatt und knapp daneben, unabhängig von Helligkeit und Kontrast.
        let projection = Projection(quad.corners)
        var n: CGFloat = 0, sa: CGFloat = 0, sb: CGFloat = 0, saa: CGFloat = 0, sbb: CGFloat = 0, sab: CGFloat = 0
        for i in 0..<48 { for j in 0..<48 {
            let p = projection.image(CGPoint(x: -0.1 + 1.2 * CGFloat(i) / 47, y: -0.1 + 1.2 * CGFloat(j) / 47)), q = move(p)
            guard min(p.x, p.y, q.x, q.y) > 0.01, max(p.x, p.y, q.x, q.y) < 0.99 else { continue }
            let x = a.value(at: p), y = b.value(at: q)
            n += 1; sa += x; sb += y; saa += x * x; sbb += y * y; sab += x * y
        } }
        guard n > 400 else { return nil }
        let spread = (saa - sa * sa / n) * (sbb - sb * sb / n)
        return spread > 0 && (sab - sa * sb / n) / spread.squareRoot() > 0.8 ? moved : nil
    }
}
