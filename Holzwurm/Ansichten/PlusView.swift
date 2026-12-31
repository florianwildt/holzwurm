import StoreKit
import SwiftUI

/// Vergleicht die kostenlose Fassung mit Plus und bietet den Kauf an.
struct PlusView: View {
    @Environment(PlusStore.self) private var plus
    @Environment(\.purchase) private var purchase
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            // Bei wenig Höhe entfällt zuerst das Symbol, damit die Zeile „Favoriten“ sichtbar bleibt.
            ViewThatFits(in: .vertical) {
                content(showsLogo: true)
                content(showsLogo: false)
                ScrollView { content(showsLogo: true) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.page.ignoresSafeArea())
            .safeAreaBar(edge: .bottom) {
                VStack(spacing: 14) {
                    Button { Task { if plus.isUnavailable { await plus.load() } else { await plus.buy(purchase) } } } label: {
                        Group {
                            if plus.isUnavailable { Text("Erneut versuchen") } else if !plus.isWorking, let product = plus.product { Text("Für \(product.displayPrice) freischalten") } else { ProgressView() }
                        }.font(.headline).frame(maxWidth: .infinity).frame(minHeight: 34)
                    }.buttonStyle(GradientButtonStyle()).disabled(plus.isWorking || plus.product == nil && !plus.isUnavailable)
                    Button("Käufe wiederherstellen") { Task { await plus.restore() } }.font(.subheadline).disabled(plus.isWorking)
                }.padding(.horizontal, 20).padding(.vertical, 12)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        .problemAlert(Binding { plus.problem } set: { plus.problem = $0 })
        .task { await plus.load() }
        .onChange(of: plus.isUnlocked) { if plus.isUnlocked { dismiss() } }
    }

    private func content(showsLogo: Bool) -> some View {
        VStack(spacing: 12) {
            if showsLogo { PlusLogo(size: 84) }
            Text("Holzwurm Plus").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text("Einmal zahlen, kein Abo").font(.subheadline).foregroundStyle(.secondary).padding(.bottom, 14)
            comparison
        }.multilineTextAlignment(.center).padding(.horizontal, 20).padding(.bottom, 20)
    }

    private var comparison: some View {
        Grid(horizontalSpacing: 14, verticalSpacing: 0) {
            GridRow {
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                Text("Gratis").foregroundStyle(.secondary)
                PlusBadge(font: .subheadline.bold())
            }.frame(minHeight: 46).accessibilityHidden(true)
            included("Scannen ohne Limit")
            included("Belegerkennung")
            included("Volltextsuche")
            included("iCloud Drive")
            Divider()
            GridRow {
                Text("Favoriten").frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: "1").foregroundStyle(.secondary)
                Text("beliebig")
            }.fontWeight(.semibold).frame(minHeight: 46)
        }
        .font(.subheadline).padding(.horizontal, 16).padding(.vertical, 6)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
    }

    @ViewBuilder private func included(_ title: LocalizedStringKey) -> some View {
        Divider()
        GridRow {
            Text(title).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            check
            check
        }.frame(minHeight: 46)
    }

    private var check: some View { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.accentColor).accessibilityLabel("Enthalten") }
}

/// Karte oben in den Einstellungen: Der Preis kauft sofort, der Rest zeigt den Vergleich.
struct PlusSection: View {
    let showComparison: () -> Void
    @Environment(PlusStore.self) private var plus
    @Environment(\.purchase) private var purchase

    var body: some View {
        Section {
            HStack(spacing: 14) {
                Button(action: showComparison) {
                    HStack(spacing: 14) {
                        PlusLogo(size: 54)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Holzwurm Plus").font(.headline)
                            Text("Beliebig viele Favoriten").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }.contentShape(.rect)
                }.buttonStyle(.plain).allowsHitTesting(!plus.isUnlocked).accessibilityRemoveTraits(plus.isUnlocked ? .isButton : [])
                if plus.isUnlocked {
                    Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Color.accentColor).accessibilityLabel("Freigeschaltet")
                } else if !plus.isWorking, let product = plus.product {
                    Button { Task { await plus.buy(purchase) } } label: {
                        Text(product.displayPrice).font(.subheadline.bold()).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8)
                            .background(LinearGradient.plus, in: .capsule).fixedSize().contentShape(.capsule)
                    }.buttonStyle(.plain).accessibilityLabel("Für \(product.displayPrice) freischalten")
                } else if !plus.isUnavailable {
                    ProgressView()
                }
            }
            if !plus.isUnlocked { Button("Käufe wiederherstellen") { Task { await plus.restore() } }.disabled(plus.isWorking) }
        }
        .task { await plus.load() }
    }
}

/// Kennzeichnet, was erst mit Plus geht.
struct PlusBadge: View {
    var font = Font.caption.bold()
    var body: some View { Text(verbatim: "Plus").font(font).foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 3).background(LinearGradient.plus, in: .capsule).fixedSize() }
}

private struct PlusLogo: View {
    let size: CGFloat
    var body: some View { Image(.logo).resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true) }
}

private extension LinearGradient {
    @MainActor static let plus = LinearGradient(colors: GradientButtonStyle.colors, startPoint: .leading, endPoint: .trailing)
}
