import StoreKit
import SwiftUI

/// Holzwurm Plus: ein einmaliger Kauf für beliebig viele Favoriten. Alles andere ist kostenlos.
@MainActor @Observable final class PlusStore {
    static let productID = "de.holzwurm.scanner.plus"
    private static let freeFavorites = 1

    private(set) var product: Product?
    private(set) var isUnlocked = false
    private(set) var isWorking = false
    /// Das Angebot ließ sich nicht laden, etwa ohne Verbindung.
    private(set) var isUnavailable = false
    var problem: String?
    @ObservationIgnored private var updates: Task<Void, Never>?

    init() {
        // Käufe auf anderen Geräten, spätere Zustimmungen der Eltern und Erstattungen kommen hier an.
        updates = Task { [weak self] in
            await self?.refresh()
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await load() }
    }

    /// Vorhandene Favoriten bleiben immer nutzbar, auch nach einer Erstattung; begrenzt ist nur das Hinzufügen.
    func allowsFavorite(after count: Int) -> Bool { isUnlocked || count < Self.freeFavorites }

    /// Holt Preis und Kaufangebot. Ohne Verbindung bleibt das Angebot leer und wird beim nächsten Anzeigen oder auf Tippen erneut geladen.
    func load() async {
        guard product == nil else { return }
        isUnavailable = false
        product = try? await Product.products(for: [Self.productID]).first
        isUnavailable = product == nil
    }

    func buy(_ purchase: PurchaseAction) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            guard let product else { return }
            if case .success(.verified(let transaction)) = try await purchase(product) {
                await transaction.finish()
                await refresh()
            }
        } catch StoreKitError.userCancelled {
        } catch { problem = error.localizedDescription }
    }

    func restore() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await AppStore.sync()
            await refresh()
            if !isUnlocked { problem = String(localized: "Kein Kauf gefunden.") }
        } catch StoreKitError.userCancelled {
        } catch { problem = error.localizedDescription }
    }

    /// Fragt den Stand bei StoreKit ab; das geht auch ohne Verbindung.
    private func refresh() async {
        var found = false
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement, transaction.productID == Self.productID, transaction.revocationDate == nil { found = true }
        }
        isUnlocked = found
    }
}
