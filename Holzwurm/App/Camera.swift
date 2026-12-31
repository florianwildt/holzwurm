@preconcurrency import AVFoundation
import CoreImage
import Observation
import SwiftUI
import UIKit

/// Kamera mit Live-Randerkennung. Im automatischen Modus löst sie aus, sobald eine Seite ruhig im Bild liegt, und wartet
/// danach, bis die nächste Seite kommt.
@MainActor @Observable final class Camera {
    enum State { case starting, running, denied, unavailable }
    private(set) var state = State.starting
    /// Fortschritt bis zur automatischen Aufnahme, 0 bis 1.
    private(set) var progress = 0.0
    private(set) var captureCount = 0
    private(set) var isCapturing = false
    var capturesAutomatically = true { didSet { if capturesAutomatically != oldValue { shutter.reset(); progress = 0 } } }
    /// Die Automatik nimmt kein Blatt auf, das in `sheets` schon vorkommt.
    var avoidsDuplicates = false { didSet { if avoidsDuplicates != oldValue { check = SheetCheck(); if !avoidsDuplicates, shutter.step == .sameSheet { shutter.release() } } } }
    @ObservationIgnored var sheets: SheetMemory?
    /// Ein schon gescanntes Blatt liegt im Bild, und der Hinweis darauf ist angebracht.
    private(set) var seesDuplicate = false
    var flash = FlashSetting.auto { didSet { if flash != .auto { setLight(false) } } }
    @ObservationIgnored var onPhoto: ((Data, CaptureReport?, SheetPrint?) -> Void)?
    @ObservationIgnored var onQuad: ((Quad?) -> Void)?
    /// Der genaue Blick läuft: ungefähre Lage, falls bekannt; `isOn` ist falsch, sobald er fertig ist.
    @ObservationIgnored var onSearch: ((_ isOn: Bool, Quad?) -> Void)?
    @ObservationIgnored private var searchStart: Double?
    /// Mitte der gezeigten Seite in der Vorschau; nil ohne Rahmen.
    @ObservationIgnored fileprivate(set) var pageCenter: CGPoint?

    let session = AVCaptureSession()
    @ObservationIgnored private let queue = DispatchQueue(label: "camera")
    @ObservationIgnored private let output = AVCapturePhotoOutput()
    @ObservationIgnored private let frames = FrameReader()
    @ObservationIgnored private(set) var device: AVCaptureDevice?
    @ObservationIgnored private var isConfigured = false
    @ObservationIgnored private var wantsToRun = false
    @ObservationIgnored private var photoReader: PhotoReader?
    @ObservationIgnored var captureAngle: CGFloat = 90 { didSet { frames.setQuarterTurns(Int((captureAngle / 90).rounded())) } }

    @ObservationIgnored private var tracker = QuadTracker()

    @ObservationIgnored private var shutter = AutoShutter()
    @ObservationIgnored private var log = CaptureLog()
    @ObservationIgnored private var check = SheetCheck()
    @ObservationIgnored private var sheetPrint: SheetPrint?
    @ObservationIgnored private var lastCapture = 0.0
    @ObservationIgnored private var report: CaptureReport?
    /// Lage der Seite im letzten Bild, für die Schärfe des Fotos.
    @ObservationIgnored private var lastQuad: Quad?
    /// Unscharfe Fotos derselben Seite; behalten wird am Ende das schärfste.
    @ObservationIgnored private var rejected: [(data: Data, sharpness: CGFloat, report: CaptureReport?)] = []
    @ObservationIgnored private var rejectedPlace: CGPoint?
    @ObservationIgnored private var missing = 0
    @ObservationIgnored private var blurStart: Double?
    @ObservationIgnored private var lastFocus = 0.0
    @ObservationIgnored private var isLit = false
    @ObservationIgnored private var darkFrames = 0
    @ObservationIgnored private var lastPage = 0.0

    func start() async {
        wantsToRun = true
        #if targetEnvironment(simulator)
        state = .running
        #else
        if !isConfigured {
            guard await AVCaptureDevice.requestAccess(for: .video) else { state = .denied; return }
            guard !isConfigured else { return resume() }
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else { state = .unavailable; return }
            self.device = device
            isConfigured = true
            frames.onResult = { [weak self] finding, result, sharpness in Task { @MainActor in self?.receive(finding, result, sharpness) } }
            frames.onPrint = { [weak self] print in Task { @MainActor in await self?.receive(print) } }
            let session = session, output = output, frames = frames
            let ready = await withCheckedContinuation { continuation in
                queue.async { continuation.resume(returning: Self.configure(session, device, output, frames)) }
            }
            guard ready else { state = .unavailable; return }
        }
        resume()
        #endif
    }

    private func resume() {
        guard wantsToRun, state != .unavailable else { return }
        state = .running
        let session = session
        queue.async { if !session.isRunning { session.startRunning() } }
    }

    func stop() {
        wantsToRun = false
        keepRejected()
        setLight(false); blurStart = nil; lastQuad = nil
        shutter.reset(); check = SheetCheck(); seesDuplicate = false; progress = 0; tracker = QuadTracker(); log = CaptureLog(); searchStart = nil; onQuad?(nil); onSearch?(false, nil)
        frames.reset()
        let session = session
        queue.async { if session.isRunning { session.stopRunning() } }
    }

    nonisolated private static func configure(_ session: AVCaptureSession, _ device: AVCaptureDevice, _ output: AVCapturePhotoOutput, _ frames: FrameReader) -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return false }
        session.addInput(input)
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        // 12 Megapixel genügen für Dokumente und halten die App schnell.
        let sizes = device.activeFormat.supportedMaxPhotoDimensions
        if let size = sizes.filter({ $0.width <= 4100 }).max(by: { $0.width < $1.width }) ?? sizes.first { output.maxPhotoDimensions = size }
        output.maxPhotoQualityPrioritization = .balanced
        if output.isResponsiveCaptureSupported { output.isResponsiveCaptureEnabled = true }
        let video = AVCaptureVideoDataOutput()
        video.alwaysDiscardsLateVideoFrames = true
        video.setSampleBufferDelegate(frames, queue: DispatchQueue(label: "camera.frames"))
        if session.canAddOutput(video) { session.addOutput(video) }
        // Die Randerkennung liest die Helligkeitsebene direkt aus.
        let format = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        if video.availableVideoPixelFormatTypes.contains(format) { video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: format] }
        if (try? device.lockForConfiguration()) != nil {
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isAutoFocusRangeRestrictionSupported { device.autoFocusRangeRestriction = .near }
            device.unlockForConfiguration()
        }
        return true
    }

    func focus(at point: CGPoint) {
        guard let device else { return }
        queue.async {
            guard (try? device.lockForConfiguration()) != nil else { return }
            if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = point; device.focusMode = .continuousAutoFocus }
            if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = point; device.exposureMode = .continuousAutoExposure }
            device.unlockForConfiguration()
        }
    }

    func capture() { capture(isAutomatic: false) }

    private func capture(isAutomatic: Bool) {
        guard state == .running, !isCapturing else { return }
        #if targetEnvironment(simulator)
        isCapturing = true
        let number = captureCount
        Task {
            // Abwechselnd gerade, kopfstehend und mit umgeknickter Ecke, damit sich der Ablauf im Simulator prüfen lässt.
            let data = await Task.detached { ImageTools.jpeg(SampleScene.photo(foldedCorner: number % 3 == 2 ? 0.12 : 0, quarterTurns: number % 3 == 1 ? 2 : 0), quality: 0.9) }.value
            finishCapture(data)
        }
        #else
        guard session.isRunning, let connection = output.connection(with: .video) else { return }
        isCapturing = true
        report = log.finish(at: CACurrentMediaTime(), isAutomatic: isAutomatic, wasWaiting: capturesAutomatically, isRetake: !rejected.isEmpty)
        sheetPrint = check.print
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        settings.maxPhotoDimensions = output.maxPhotoDimensions
        settings.photoQualityPrioritization = .balanced
        let mode: AVCaptureDevice.FlashMode = switch flash { case .auto: .auto; case .on: .on; case .off: .off }
        // Leuchtet das Dauerlicht schon, braucht es keinen Blitz.
        if !isLit, output.supportedFlashModes.contains(mode) { settings.flashMode = mode }
        if connection.isVideoRotationAngleSupported(captureAngle) { connection.videoRotationAngle = captureAngle }
        let quad = isAutomatic ? lastQuad?.rotated(Int((captureAngle / 90).rounded())) : nil
        let reader = PhotoReader { [weak self] data in
            Task {
                let sharpness: CGFloat? = if let quad, let data { await Self.sharpness(data, quad) } else { nil }
                await self?.finishCapture(data, sharpness: sharpness)
            }
        }
        photoReader = reader
        output.capturePhoto(with: settings, delegate: reader)
        #endif
    }

    @concurrent nonisolated private static func sharpness(_ data: Data, _ quad: Quad) async -> CGFloat? {
        guard let photo = ImageTools.load(data, maxDimension: 2000), let gray = GrayBitmap(photo) else { return nil }
        return Sharpness.measure(quad, in: gray)
    }

    /// `sharpness`: nur bei automatischen Aufnahmen und nur, wenn die Seite genug zum Messen zeigt.
    private func finishCapture(_ photo: Data?, sharpness: CGFloat? = nil) {
        isCapturing = false; photoReader = nil
        var data = photo
        if let photo, let sharpness, sharpness < Sharpness.photoLimit {
            rejected.append((photo, sharpness, report))
            // Neu scharfstellen und noch einmal aufnehmen, bis zu zweimal. Danach zählt das schärfste der drei Fotos.
            if rejected.count < 3, wantsToRun {
                shutter.reset(); progress = 0; report = nil; blurStart = nil
                if let lastQuad { refocus(on: lastQuad) }
                rejectedPlace = lastQuad?.center; missing = 0
                lightIfHelpful()
                return
            }
            if let best = rejected.max(by: { $0.sharpness < $1.sharpness }) { data = best.data; report = best.report }
        }
        // Schlägt die Wiederholung fehl, bleibt das beste bisherige Foto.
        if data == nil, let best = rejected.max(by: { $0.sharpness < $1.sharpness }) { data = best.data; report = best.report }
        rejected = []; blurStart = nil
        shutter.didCapture(); check.didCapture(); progress = 0
        lastCapture = CACurrentMediaTime(); seesDuplicate = false
        guard let data else { return }
        captureCount += 1
        onPhoto?(data, report, sheetPrint)
        report = nil; sheetPrint = nil
    }

    /// Ist die Seite weg, bevor ein schärferes Foto gelang, bleibt das beste bisherige. Verloren geht keine Seite.
    private func keepRejected() {
        guard !isCapturing, let best = rejected.max(by: { $0.sharpness < $1.sharpness }) else { return }
        rejected = []; blurStart = nil
        captureCount += 1
        onPhoto?(best.data, best.report, sheetPrint)
        sheetPrint = nil
    }

    private func receive(_ quick: CornerDetector.Finding?, _ result: LiveOutline.Result, _ sharpness: CGFloat?) {
        guard wantsToRun else { return }
        // Die Automatik urteilt nach dem unveränderten Fund, der Rahmen zeigt den beruhigten.
        var finding: CornerDetector.Finding?
        if case .found(let found) = result { finding = found }
        let shown = tracker.update(finding.map { $0.fitted ?? $0.quad })
        onQuad?(shown)
        showSearch(result, shown, near: quick?.quad)
        guard !isCapturing else { return }
        if let finding { lastQuad = finding.quad }
        if !rejected.isEmpty, case .found = result {
            missing = finding == nil ? missing + 1 : 0
            let distance = if let finding, let rejectedPlace { hypot(finding.quad.center.x - rejectedPlace.x, finding.quad.center.y - rejectedPlace.y) } else { CGFloat(0) }
            if missing >= 3 || distance > 0.2 { keepRejected(); shutter.reset() }
        }
        let brightness = brightness
        lightIfDark(brightness, hasPage: finding != nil || quick != nil)
        // Solange der genaue Blick läuft, wartet die Automatik, statt die Seite für verschwunden zu halten.
        if case .found = result { shutter.update(finding, isFocusing: device?.isAdjustingFocus == true, isBlurred: holdsForFocus(finding?.quad, sharpness)) } else { shutter.wait(quick) }
        log.note(at: CACurrentMediaTime(), quick: quick, result: result, shutter: shutter, sharpness: sharpness, brightness: brightness, isLit: isLit)
        if seesDuplicate, !shutter.holdsSameSheet { seesDuplicate = false }
        guard capturesAutomatically else { return }
        progress = shutter.progress
        let now = CACurrentMediaTime()
        if avoidsDuplicates, finding != nil, check.wantsRead(at: now, progress: progress, isHeld: shutter.isHeld) { frames.readSheet() }
        if progress >= 1, !avoidsDuplicates || check.allowsCapture(at: now) { capture(isAutomatic: true) }
    }

    /// Inhalt des Blatts im Bild, gelesen neben der laufenden Randerkennung.
    private func receive(_ print: SheetPrint?) async {
        var verdict = SheetPrint.Verdict.unclear
        if let print, let sheets { verdict = await sheets.verdict(on: print) }
        guard let decision = check.didRead(print, verdict), avoidsDuplicates, capturesAutomatically, !isCapturing else { return }
        switch decision {
        case .release: shutter.release()
        case .hold:
            shutter.hold(); progress = 0
            // Gleich nach der Aufnahme bewegt sich oft nur die Hand; dann bleibt der Hinweis aus.
            if CACurrentMediaTime() - lastCapture > 3 { seesDuplicate = true }
        }
    }

    /// Hält die Automatik auf, solange die Seite unscharf ist, und stellt auf sie scharf. Hilft das nicht gleich, kommt Licht
    /// dazu. Erst nach acht Sekunden geht es trotzdem weiter, damit die Automatik nie ganz hängt.
    private func holdsForFocus(_ quad: Quad?, _ sharpness: CGFloat?) -> Bool {
        guard let quad, let sharpness, sharpness < Sharpness.liveLimit else { blurStart = nil; followFocus(); return false }
        let now = CACurrentMediaTime(), start = blurStart ?? now
        blurStart = start
        // Verwackelte Einzelbilder lösen noch kein Scharfstellen aus.
        if now - start > 0.3, now - lastFocus > 1.5, device?.isAdjustingFocus != true { refocus(on: quad) }
        if now - start > 1.2 { lightIfHelpful() }
        return now - start < 8
    }

    private func refocus(on quad: Quad) {
        lastFocus = CACurrentMediaTime()
        guard let device else { return }
        let center = quad.center
        queue.async {
            guard device.isFocusModeSupported(.autoFocus), (try? device.lockForConfiguration()) != nil else { return }
            if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = center }
            device.focusMode = .autoFocus
            device.unlockForConfiguration()
        }
    }

    /// Nach dem einmaligen Scharfstellen folgt der Fokus wieder von selbst.
    private func followFocus() {
        guard let device, device.focusMode == .locked, !device.isAdjustingFocus else { return }
        queue.async {
            guard device.isFocusModeSupported(.continuousAutoFocus), (try? device.lockForConfiguration()) != nil else { return }
            device.focusMode = .continuousAutoFocus
            device.unlockForConfiguration()
        }
    }

    /// Helligkeit der Szene in Blendenstufen, aus Blende, Belichtungszeit und Empfindlichkeit; um 2 im hellen Zimmer.
    private var brightness: Double? {
        guard let device, device.iso > 0, device.exposureDuration.seconds > 0 else { return nil }
        let aperture = Double(device.lensAperture)
        return log2(aperture * aperture / device.exposureDuration.seconds) - log2(Double(device.iso) / 3.125) + Double(device.exposureTargetOffset)
    }

    /// Steht der Blitz auf „Automatisch“, geht bei Dunkelheit das Dauerlicht an: Damit findet die Kamera auch die Schärfe, ein Blitz
    /// käme dafür zu spät. Nur mit einer Seite im Bild, damit eine verdeckte Kamera nicht leuchtet.
    private func lightIfDark(_ brightness: Double?, hasPage: Bool) {
        let now = CACurrentMediaTime()
        if hasPage { lastPage = now }
        if isLit { if now - lastPage > 8 { setLight(false) }; return }
        darkFrames = flash == .auto && hasPage && (brightness ?? 0) < -2.7 ? darkFrames + 1 : 0
        if darkFrames >= 5 { setLight(true) }
    }

    /// Licht gegen Unschärfe, auch wenn es nur mäßig dunkel ist. In hellem Licht brächte es nichts.
    private func lightIfHelpful() {
        if flash == .auto, let brightness, brightness < 1.5 { setLight(true) }
    }

    private func setLight(_ isOn: Bool) {
        darkFrames = 0
        guard isOn != isLit, let device, device.hasTorch, !isOn || device.isTorchAvailable else { return }
        isLit = isOn
        queue.async {
            guard (try? device.lockForConfiguration()) != nil else { return }
            if isOn { try? device.setTorchModeOn(level: 0.5) } else { device.torchMode = .off }
            device.unlockForConfiguration()
        }
    }

    /// Kurze Prüfungen bleiben unsichtbar, damit nichts aufblitzt; auch ein noch stehender Rahmen geht vor.
    private func showSearch(_ result: LiveOutline.Result, _ shown: Quad?, near quad: Quad?) {
        // Gefunden, aber der Rahmen bestätigt noch: Die Winkel bleiben stehen, damit sie gleich einrasten.
        if case .found(.some) = result, shown == nil, !isCapturing { return }
        guard case .checking = result, !isCapturing else { searchStart = nil; onSearch?(false, nil); return }
        let start = searchStart ?? CACurrentMediaTime()
        searchStart = start
        if shown == nil, CACurrentMediaTime() - start >= 0.3 { onSearch?(true, quad) }
    }
}

/// Reicht einzelne Bilder an die Randerkennung; ist sie noch beschäftigt, werden Bilder übersprungen.
private final class FrameReader: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    var onResult: (@Sendable (CornerDetector.Finding?, LiveOutline.Result, CGFloat?) -> Void)?
    var onPrint: (@Sendable (SheetPrint?) -> Void)?
    private var readsSheet = false
    private let live = LiveOutline()
    private let lock = NSLock()
    private var isBusy = false
    private var last = 0.0
    private var quarterTurns = 1

    func setQuarterTurns(_ turns: Int) { lock.withLock { quarterTurns = turns } }
    func reset() { Task { await live.reset() } }
    /// Liest das Blatt im nächsten Bild, in dem es sicher gefunden ist.
    func readSheet() { lock.withLock { readsSheet = true } }

    private func readSheet(_ frame: CVPixelBuffer, _ quad: Quad, _ turns: Int) {
        guard lock.withLock({ defer { readsSheet = false }; return readsSheet }) else { return }
        // Eine Kopie, damit die Kamera ihren Bildspeicher gleich zurückbekommt.
        let picture = CIImage(cvPixelBuffer: frame), copy = ImageTools.context.createCGImage(picture, from: picture.extent)
        Task.detached(priority: .userInitiated) { [self] in
            guard let copy else { onPrint?(nil); return }
            onPrint?(await SheetPrint.read(ImageTools.rotated(copy, quarterTurns: turns), quad.rotated(turns)))
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = sampleBuffer.presentationTimeStamp.seconds
        guard time - last > 0.08, let buffer = sampleBuffer.imageBuffer, lock.withLock({ if isBusy { return false }; isBusy = true; return true }) else { return }
        last = time
        nonisolated(unsafe) let frame = buffer
        Task.detached(priority: .userInitiated) { [self] in
            let finding = await CornerDetector.quick(frame), turns = lock.withLock { quarterTurns }
            let result = await live.update(finding, in: CIImage(cvPixelBuffer: frame), quarterTurns: turns)
            var sharpness: CGFloat?
            if case .found(let page?) = result {
                if let gray = GrayBitmap(frame, maxDimension: 1440) { sharpness = Sharpness.measure(page.quad, in: gray) }
                readSheet(frame, page.quad, turns)
            }
            lock.withLock { isBusy = false }
            onResult?(finding, result, sharpness)
        }
    }
}

private final class PhotoReader: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let completion: @Sendable (Data?) -> Void
    init(_ completion: @escaping @Sendable (Data?) -> Void) { self.completion = completion }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        completion(error == nil ? photo.fileDataRepresentation() : nil)
    }
}

// MARK: - Vorschau

struct CameraPreview: UIViewRepresentable {
    let camera: Camera
    /// Kurz nach einer Aufnahme bleibt der Rahmen geschlossen.
    let isConfirming: Bool

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = camera.session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.camera = camera
        camera.onQuad = { [weak view] in view?.show($0) }
        camera.onSearch = { [weak view] in view?.search($0, near: $1) }
        view.addGestureRecognizer(UITapGestureRecognizer(target: view, action: #selector(PreviewView.tapped)))
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        if camera.state == .running { view.followRotation() }
        view.setConfirming(isConfirming)
        view.fill(camera.capturesAutomatically && !isConfirming ? camera.progress : 1, isStrong: camera.capturesAutomatically || isConfirming)
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        weak var camera: Camera?
        private let frameLayer = CALayer(), outline = CAShapeLayer(), progressLine = CAShapeLayer(), searchCorners = SearchCorners(color: UIColor.accent.cgColor)
        private var isConfirming = false
        private var coordinator: AVCaptureDevice.RotationCoordinator?
        private var observations: [NSKeyValueObservation] = []

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .black
            outline.lineWidth = 3; outline.lineJoin = .round
            outline.strokeColor = UIColor.white.withAlphaComponent(0.75).cgColor
            outline.fillColor = UIColor.accent.withAlphaComponent(0.14).cgColor
            progressLine.lineJoin = .round; progressLine.lineCap = .round
            progressLine.strokeColor = UIColor.accent.cgColor
            progressLine.fillColor = nil
            frameLayer.opacity = 0
            frameLayer.addSublayer(outline); frameLayer.addSublayer(progressLine)
            layer.addSublayer(frameLayer)
            layer.addSublayer(searchCorners)
        }
        required init?(coder: NSCoder) { fatalError() }

        /// Vorschau und Aufnahme folgen der Lage des Geräts.
        func followRotation() {
            guard coordinator == nil, let device = camera?.device else { return }
            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
            self.coordinator = coordinator
            observations = [
                coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] coordinator, _ in
                    let angle = coordinator.videoRotationAngleForHorizonLevelPreview
                    Task { @MainActor in if let connection = self?.previewLayer.connection, connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle } }
                },
                coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [weak self] coordinator, _ in
                    let angle = coordinator.videoRotationAngleForHorizonLevelCapture
                    Task { @MainActor in self?.camera?.captureAngle = angle }
                },
            ]
        }

        /// Die blaue Linie läuft mit dem Fortschritt der Automatik um die Seite. Ohne Automatik ist der Rahmen immer geschlossen.
        func fill(_ progress: Double, isStrong: Bool) {
            guard progressLine.strokeEnd != progress || progressLine.lineWidth != (isStrong ? 6 : 3) else { return }
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.15)
            // Runde Linienenden wären sonst auch ohne Fortschritt als Punkt zu sehen.
            progressLine.opacity = progress > 0 ? 1 : 0
            progressLine.strokeEnd = progress
            progressLine.lineWidth = isStrong ? 6 : 3
            CATransaction.commit()
        }

        func setConfirming(_ value: Bool) {
            isConfirming = value
            if value { searchCorners.stop() }
        }

        /// Eckwinkel statt Rahmen, solange das Blatt noch nicht sicher gefunden ist.
        func search(_ isOn: Bool, near quad: Quad?) {
            guard isOn, !isConfirming else { searchCorners.stop(); return }
            searchCorners.search(around: quad.map { $0.corners.map { previewLayer.layerPointConverted(fromCaptureDevicePoint: $0) } }, breathes: !UIAccessibility.isReduceMotionEnabled)
        }

        func show(_ quad: Quad?) {
            // Kommt und geht weich; die Deckkraft blendet Core Animation von selbst über.
            guard let quad else { frameLayer.opacity = 0; camera?.pageCenter = nil; return }
            let path = CGMutablePath()
            let points = quad.corners.map { previewLayer.layerPointConverted(fromCaptureDevicePoint: $0) }
            camera?.pageCenter = Quad(corners: points).center
            path.addLines(between: points)
            path.closeSubpath()
            searchCorners.lock(onto: points)
            guard frameLayer.opacity > 0 else {
                for line in [outline, progressLine] { line.removeAnimation(forKey: "path"); line.path = path }
                frameLayer.opacity = 1
                return
            }
            // Etwas länger als der Abstand zweier Funde, damit die Bewegung nicht stockt.
            let animation = CABasicAnimation(keyPath: "path")
            animation.fromValue = outline.presentation()?.path ?? outline.path
            animation.duration = 0.16
            for line in [outline, progressLine] { line.path = path; line.add(animation, forKey: "path") }
        }

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            camera?.focus(at: previewLayer.captureDevicePointConverted(fromLayerPoint: gesture.location(in: self)))
        }
    }
}
