import Foundation
import Observation

enum FlashSetting: String, CaseIterable { case auto, on, off }
enum StartScreen: String, CaseIterable { case camera, documents }

/// Merkt sich das letzte Setup dauerhaft.
@MainActor @Observable final class AppSettings {
    private let store = UserDefaults.standard
    var capturesAutomatically: Bool { didSet { store.set(capturesAutomatically, forKey: "capturesAutomatically") } }
    var color: PageColor { didSet { store.set(color.rawValue, forKey: "color") } }
    var flash: FlashSetting { didSet { store.set(flash.rawValue, forKey: "flash") } }
    var compression: Compression { didSet { store.set(compression.rawValue, forKey: "compression") } }
    var fillsCorners: Bool { didSet { store.set(fillsCorners, forKey: "fillsCorners") } }
    var copiesToCloud: Bool { didSet { store.set(copiesToCloud, forKey: "copiesToCloud") } }
    var startScreen: StartScreen { didSet { store.set(startScreen.rawValue, forKey: "startScreen") } }
    var keepsOriginals: Bool { didSet { store.set(keepsOriginals, forKey: "keepsOriginals") } }

    /// Ohne iCloud-Anmeldung bleiben Scans auf dem iPhone; die Kopie folgt, sobald iCloud verfügbar ist.
    static var cloudIsAvailable: Bool { FileManager.default.ubiquityIdentityToken != nil }
    var usesCloud: Bool { copiesToCloud && Self.cloudIsAvailable }

    init() {
        store.register(defaults: ["capturesAutomatically": false, "compression": Compression.balanced.rawValue, "fillsCorners": true, "copiesToCloud": true, "keepsOriginals": true])
        capturesAutomatically = store.bool(forKey: "capturesAutomatically")
        color = store.string(forKey: "color").flatMap(PageColor.init) ?? .color
        flash = store.string(forKey: "flash").flatMap(FlashSetting.init) ?? .auto
        // Die frühere vierte Stufe „Sehr scharf“ gilt jetzt als „Groß“.
        compression = Compression(rawValue: min(store.integer(forKey: "compression"), Compression.sharp.rawValue)) ?? .balanced
        fillsCorners = store.bool(forKey: "fillsCorners")
        copiesToCloud = store.bool(forKey: "copiesToCloud")
        startScreen = store.string(forKey: "startScreen").flatMap(StartScreen.init) ?? .camera
        keepsOriginals = store.bool(forKey: "keepsOriginals")
    }
}
