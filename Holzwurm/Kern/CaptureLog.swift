import CoreGraphics
import Foundation

/// Zu jeder Aufnahme: was die Automatik davor gesehen hat und woran sie hing. Liegt in „Scan.json“ neben den Originalfotos und
/// enthält nur Zeiten, Ecken und Sicherheiten, keine Bilder und keinen Text.
struct CaptureReport: Codable, Sendable {
    var isAutomatic: Bool
    /// Ob die Automatik eingeschaltet war.
    var wasWaiting: Bool
    /// Sekunden seit der letzten Aufnahme oder dem Start der Kamera.
    var seconds: Double
    /// Wie viele Bilder auf jeden Zustand entfielen.
    var steps: [String: Int]
    /// Die letzten Bilder: Sekunden vor der Aufnahme, Zustand, Fortschritt in Prozent, Sicherheit des schnellen Funds, Ecken in
    /// Promille, Schärfe in Prozent, Helligkeit in Blendenstufen; `genau` heißt, dass der mitgeführte Rahmen galt, `Licht`, dass die
    /// Leuchte an war.
    var frames: [String]
    /// Die Aufnahme davor war unscharf und wurde verworfen.
    var isRetake: Bool?
}

struct CaptureLog {
    private struct Frame { var time: Double, step: String, progress: Double, confidence: Float?, quad: Quad?, isPrecise: Bool, sharpness: CGFloat?, brightness: Double?, isLit: Bool }
    private var frames: [Frame] = [], steps: [String: Int] = [:], start: Double?
    /// Rund zwanzig Sekunden.
    private let limit = 200

    mutating func note(at time: Double, quick: CornerDetector.Finding?, result: LiveOutline.Result, shutter: AutoShutter, sharpness: CGFloat? = nil, brightness: Double? = nil, isLit: Bool = false) {
        start = start ?? time
        var used: Quad?, step = "prüft genau"
        if case .found(let finding) = result { used = finding?.quad; step = shutter.step.rawValue }
        steps[step, default: 0] += 1
        frames.append(Frame(time: time, step: step, progress: shutter.progress, confidence: quick?.confidence, quad: used ?? quick?.quad, isPrecise: used != nil && used != quick?.quad, sharpness: sharpness, brightness: brightness, isLit: isLit))
        if frames.count > limit { frames.removeFirst(frames.count - limit) }
    }

    /// Gibt das Protokoll bis zur Aufnahme zurück und beginnt ein neues.
    mutating func finish(at time: Double, isAutomatic: Bool, wasWaiting: Bool, isRetake: Bool) -> CaptureReport {
        let lines = frames.map { frame in
            let corners = frame.quad.map { $0.corners.map { "\(Int(($0.x * 1000).rounded())),\(Int(($0.y * 1000).rounded()))" }.joined(separator: " ") } ?? "-"
            let confidence = frame.confidence.map { String(format: "%.2f", $0) } ?? "-"
            return String(format: "%.1f", time - frame.time) + " | \(frame.step) | \(Int(frame.progress * 100)) | \(confidence)\(frame.isPrecise ? " genau" : "") | \(corners)"
                + " | " + (frame.sharpness.map { "\(Int($0 * 100))" } ?? "-") + " | " + (frame.brightness.map { String(format: "%.1f", $0) } ?? "-") + (frame.isLit ? " Licht" : "")
        }
        let report = CaptureReport(isAutomatic: isAutomatic, wasWaiting: wasWaiting, seconds: ((time - (start ?? time)) * 10).rounded() / 10, steps: steps, frames: lines, isRetake: isRetake ? true : nil)
        self = CaptureLog()
        start = time
        return report
    }
}
