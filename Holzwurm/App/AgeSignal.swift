import DeclaredAgeRange
import UIKit

/// Fragt die Altersgruppe ab, wo das Gesetz es von jeder App verlangt, etwa in Kalifornien und Texas. Ob das zutrifft, entscheidet das System.
/// Die App hat keine Inhalte mit Altersgrenze; die Antwort wird deshalb weder ausgewertet noch gespeichert.
@MainActor enum AgeSignal {
    private static let key = "requestedAgeSignal"
    private static var isAsking = false

    /// Einmal je Installation. Ohne Antwort, etwa offline, folgt der nächste Versuch beim nächsten Öffnen.
    static func requestIfRequired() async {
        guard !isAsking, !UserDefaults.standard.bool(forKey: key) else { return }
        isAsking = true
        defer { isAsking = false }
        let service = AgeRangeService.shared
        guard let required = try? await service.requiredRegulatoryFeatures, required.contains(.declaredAgeRangeRequired), let presenter,
              (try? await service.requestAgeRange(ageGates: 13, 16, 18, in: presenter)) != nil else { return }
        UserDefaults.standard.set(true, forKey: key)
    }

    /// Die oberste Ansicht, denn beim Start kann schon die Dokumentenliste über der Kamera liegen.
    private static var presenter: UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
