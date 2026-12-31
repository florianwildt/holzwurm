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
    var flash = FlashSetting.auto
    @ObservationIgnored var onPhoto: ((Data, CaptureReport?) -> Void)?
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
    @ObservationIgnored private var report: CaptureReport?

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
            frames.onResult = { [weak self] finding, result in Task { @MainActor in self?.receive(finding, result) } }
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
        shutter.reset(); progress = 0; tracker = QuadTracker(); log = CaptureLog(); searchStart = nil; onQuad?(nil); onSearch?(false, nil)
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
        report = log.finish(at: CACurrentMediaTime(), isAutomatic: isAutomatic, wasWaiting: capturesAutomatically)
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        settings.maxPhotoDimensions = output.maxPhotoDimensions
        settings.photoQualityPrioritization = .balanced
        let mode: AVCaptureDevice.FlashMode = switch flash { case .auto: .auto; case .on: .on; case .off: .off }
        if output.supportedFlashModes.contains(mode) { settings.flashMode = mode }
        if connection.isVideoRotationAngleSupported(captureAngle) { connection.videoRotationAngle = captureAngle }
        let reader = PhotoReader { [weak self] data in Task { @MainActor in self?.finishCapture(data) } }
        photoReader = reader
        output.capturePhoto(with: settings, delegate: reader)
        #endif
    }

    private func finishCapture(_ data: Data?) {
        isCapturing = false; photoReader = nil
        shutter.didCapture(); progress = 0
        guard let data else { return }
        captureCount += 1
        onPhoto?(data, report)
        report = nil
    }

    private func receive(_ quick: CornerDetector.Finding?, _ result: LiveOutline.Result) {
        guard wantsToRun else { return }
        // Die Automatik urteilt nach dem unveränderten Fund, der Rahmen zeigt den beruhigten.
        var finding: CornerDetector.Finding?
        if case .found(let found) = result { finding = found }
        let shown = tracker.update(finding.map { $0.fitted ?? $0.quad })
        onQuad?(shown)
        showSearch(result, shown, near: quick?.quad)
        guard !isCapturing else { return }
        // Solange der genaue Blick läuft, wartet die Automatik, statt die Seite für verschwunden zu halten.
        if case .found = result { shutter.update(finding, isFocusing: device?.isAdjustingFocus == true) } else { shutter.wait(quick) }
        log.note(at: CACurrentMediaTime(), quick: quick, result: result, shutter: shutter)
        guard capturesAutomatically else { return }
        progress = shutter.progress
        if progress >= 1 { capture(isAutomatic: true) }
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
    var onResult: (@Sendable (CornerDetector.Finding?, LiveOutline.Result) -> Void)?
    private let live = LiveOutline()
    private let lock = NSLock()
    private var isBusy = false
    private var last = 0.0
    private var quarterTurns = 1

    func setQuarterTurns(_ turns: Int) { lock.withLock { quarterTurns = turns } }
    func reset() { Task { await live.reset() } }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = sampleBuffer.presentationTimeStamp.seconds
        guard time - last > 0.08, let buffer = sampleBuffer.imageBuffer, lock.withLock({ if isBusy { return false }; isBusy = true; return true }) else { return }
        last = time
        nonisolated(unsafe) let frame = buffer
        Task.detached(priority: .userInitiated) { [self] in
            let finding = await CornerDetector.quick(frame), turns = lock.withLock { quarterTurns }
            let result = await live.update(finding, in: CIImage(cvPixelBuffer: frame), quarterTurns: turns)
            lock.withLock { isBusy = false }
            onResult?(finding, result)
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
