import SwiftUI

struct GlassButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { GlassIcon(symbol: symbol) }.buttonStyle(.plain).accessibilityLabel(title)
    }
}

struct GlassIcon: View {
    let symbol: String
    var isOn = false
    var body: some View {
        Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(width: 46, height: 46).contentShape(.circle)
            .glassEffect(isOn ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .circle)
    }
}

/// Symbol mit Beschriftung darunter, für Werkzeugleisten.
struct ToolLabel: View {
    let title: LocalizedStringKey
    let symbol: String
    var symbolColor = Color.primary
    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 19)).foregroundStyle(symbolColor).frame(height: 24)
            Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct ToolButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void
    var body: some View { Button(action: action) { ToolLabel(title: title, symbol: symbol) }.buttonStyle(.plain) }
}

/// Schaltet direkt zwischen Farbe und Schwarz-Weiß um; bei Farbe ist das Symbol eingefärbt. `selection` ist nil bei gemischter Auswahl.
struct ColorTool: View {
    let selection: PageColor?
    /// In der Systemleiste bestimmt das System die Darstellung.
    var isInToolbar = false
    let choose: (PageColor) -> Void
    private static let symbol = "circle.lefthalf.filled"
    private var tint: Color? { selection == .color ? GradientButtonStyle.pink : nil }

    var body: some View {
        Group {
            if isInToolbar {
                Button("Farbe", systemImage: Self.symbol, action: toggle).tint(tint)
            } else {
                Button(action: toggle) { ToolLabel(title: "Farbe", symbol: Self.symbol, symbolColor: tint ?? .primary) }.buttonStyle(.plain)
            }
        }
        .accessibilityValue(selection.map { Text($0.title) } ?? Text(verbatim: ""))
    }

    private func toggle() { choose(selection == .color ? .blackWhite : .color) }
}

extension PageColor {
    var title: LocalizedStringKey { self == .color ? "Farbe" : "Schwarz-Weiß" }
}

/// Seitenbild auf weißem Papier; ohne Bild ein leeres Blatt.
struct PageImage: View {
    let image: UIImage?
    var body: some View {
        if let image { Image(uiImage: image).resizable().scaledToFit() } else { Rectangle().fill(.white).aspectRatio(0.707, contentMode: .fit) }
    }
}

struct Handle: View {
    var body: some View { Capsule().fill(Color(.tertiaryLabel)).frame(width: 40, height: 5) }
}

/// Fortschritt als Kreis im Farbverlauf.
struct ProgressRing: View {
    let value: Double
    var body: some View {
        ZStack {
            Circle().stroke(Color(.systemFill), lineWidth: 4)
            Circle().trim(from: 0, to: value)
                .stroke(AngularGradient(colors: GradientButtonStyle.colors, center: .center, startAngle: .zero, endAngle: .degrees(360 * max(value, 0.01))), style: .init(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 30, height: 30).animation(.snappy, value: value)
    }
}

struct PrimaryButton: View {
    let title: LocalizedStringKey
    var symbol: String?
    var isWorking = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if isWorking { ProgressView() } else if let symbol { Image(systemName: symbol) }
                Text(title)
            }.font(.headline).frame(maxWidth: .infinity).frame(minHeight: 34)
        }.buttonStyle(GradientButtonStyle())
    }
}

/// Verlauf in den Farben des App-Symbols für die eine Hauptaktion einer Ansicht.
struct GradientButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    static let pink = Color(red: 0.88, green: 0.50, blue: 0.69)
    static let colors = [Color(red: 0.18, green: 0.57, blue: 0.97), Color(red: 0.36, green: 0.55, blue: 0.96), Color(red: 0.61, green: 0.53, blue: 0.93), pink]

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(.white).tint(.white).padding(.vertical, 7)
            .background(LinearGradient(colors: Self.colors, startPoint: .leading, endPoint: .trailing), in: .capsule)
            .contentShape(.capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
    }
}

extension View {
    func problemAlert(_ problem: Binding<String?>) -> some View {
        alert("Das hat nicht geklappt", isPresented: Binding { problem.wrappedValue != nil } set: { if !$0 { problem.wrappedValue = nil } }, presenting: problem.wrappedValue) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }
}

extension Int {
    var fileSize: String { Int64(self).formatted(.byteCount(style: .file)) }
}

extension UIColor {
    static let accent = UIColor(named: "AccentColor") ?? .systemBlue
}
extension ShapeStyle where Self == Color {
    static var accent: Color { .accentColor }
}

extension Color {
    /// Hintergrund hinter den Seiten: hell zart bläulich, dunkel wie im System.
    static let page = Color("PageBackground")
}
