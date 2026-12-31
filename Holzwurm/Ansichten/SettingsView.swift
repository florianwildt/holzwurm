import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Library.self) private var library
    @Environment(PlusStore.self) private var plus
    @Environment(\.dismiss) private var dismiss
    @State private var picksFolder = false
    @State private var showsPlus = false
    /// Der Vergleich kam beim Hinzufügen eines Favoriten; nach dem Kauf geht es dort weiter.
    @State private var wantsFavorite = false
    /// Größe einer Beispielseite mit den gewählten Einstellungen.
    @State private var sampleBytes: Int?

    private struct Key: Equatable { var compression: Compression; var color: PageColor }

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                PlusSection { wantsFavorite = false; showsPlus = true }
                Section("Beim Start öffnen") {
                    Picker("Beim Start öffnen", selection: $settings.startScreen) { ForEach(StartScreen.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                }
                Section("Scannen") {
                    VStack(alignment: .leading) {
                        Text("Standardfarbe")
                        Picker("Standardfarbe", selection: $settings.color) { ForEach(PageColor.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                    }
                    VStack(alignment: .leading) {
                        LabeledContent("Dateigröße") { if let sampleBytes { Text("≈ \(sampleBytes.fileSize) pro Seite").monospacedDigit() } }
                        Picker("Dateigröße", selection: $settings.compression) { ForEach(Compression.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                    }
                    Toggle("Umgeknickte Ecken füllen", isOn: $settings.fillsCorners)
                    Toggle("Doppelte Seiten vermeiden", isOn: $settings.avoidsDuplicates)
                }
                Section("Ablage") {
                    Toggle(isOn: $settings.copiesToCloud) { Label { Text(verbatim: "iCloud Drive") } icon: { Image(systemName: "icloud") } }.disabled(!AppSettings.cloudIsAvailable)
                    Toggle(isOn: $settings.keepsOriginals) { Label("Originale speichern", systemImage: "photo.on.rectangle") }
                    ForEach(library.favorites) { favorite in
                        NavigationLink { FavoriteView(favorite: favorite) } label: { LabeledContent { Text(favorite.rule) } label: { Label(favorite.name, systemImage: "folder") } }
                    }.onDelete(perform: library.removeFavorites)
                    let isFree = plus.allowsFavorite(after: library.favorites.count)
                    HStack {
                        Button("Favorit hinzufügen", systemImage: "plus") { if isFree { picksFolder = true } else { wantsFavorite = true; showsPlus = true } }
                        if !isFree { Spacer(); PlusBadge() }
                    }
                }
                Section { Link(destination: Website.privacy) { Label("Datenschutz", systemImage: "hand.raised") } }
            }
            .navigationTitle("Einstellungen")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig", systemImage: "checkmark") { dismiss() } } }
            .fileImporter(isPresented: $picksFolder, allowedContentTypes: [.folder]) { if case .success(let folder) = $0 { _ = library.addFavorite(folder) } }
            .sheet(isPresented: $showsPlus, onDismiss: { if wantsFavorite, plus.isUnlocked { picksFolder = true } }) { PlusView() }
        }
        .problemAlert(Binding { showsPlus ? nil : library.problem ?? plus.problem } set: { _ in library.problem = nil; plus.problem = nil })
        .task(id: Key(compression: settings.compression, color: settings.color)) {
            let compression = settings.compression, color = settings.color
            let bytes = await Task.detached(priority: .userInitiated) { PageProcessor.finish(SamplePage.image, color: color, compression: compression, lines: [])?.jpeg.count }.value
            if !Task.isCancelled { sampleBytes = bytes }
        }
    }
}

/// Einmal wie ein echter Scan aufbereitete Beispielseite.
private enum SamplePage {
    static let image = PageProcessor.render(SampleScene.photo(), PageRecipe(quad: Quad(corners: [CGPoint(x: 0.17, y: 0.2), CGPoint(x: 0.79, y: 0.17), CGPoint(x: 0.88, y: 0.83), CGPoint(x: 0.13, y: 0.86)])))
}

/// Datenschutz, Support und Impressum stehen auf einer Seite, in den dort vorhandenen Sprachen.
private enum Website {
    static var privacy: URL {
        let pages = ["de": "datenschutz", "fr": "confidentialite", "tr": "gizlilik"]
        let page = Bundle.main.preferredLocalizations.first.flatMap { pages[$0] } ?? "privacy"
        return URL(string: "https://florianwildt.github.io/holzwurm/\(page)/")!
    }
}

extension Compression {
    var title: LocalizedStringKey { switch self { case .small: "Klein"; case .balanced: "Standard"; case .sharp: "Groß" } }
}

extension StartScreen {
    var title: LocalizedStringKey { switch self { case .camera: "Kamera"; case .documents: "Dokumente" } }
}

private extension Favorite {
    var rule: String { [type?.title, issuer?.nonEmpty].compactMap { $0 }.joined(separator: " · ") }
}

private struct FavoriteView: View {
    @State var favorite: Favorite
    /// Name in der App; der Ordner selbst heißt weiter wie bisher. Leer gilt der letzte Name.
    @State private var name: String
    @Environment(Library.self) private var library

    init(favorite: Favorite) { _favorite = State(initialValue: favorite); _name = State(initialValue: favorite.name) }

    var body: some View {
        Form {
            LabeledContent("Name") {
                TextField("Name", text: $name, prompt: Text(verbatim: favorite.name)).multilineTextAlignment(.trailing).autocorrectionDisabled().submitLabel(.done)
            }
            Picker("Typ", selection: $favorite.type) {
                Text("Keiner").tag(DocumentType?.none)
                ForEach(DocumentType.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
            LabeledContent("Unternehmen") {
                TextField("Unternehmen", text: Binding { favorite.issuer ?? "" } set: { favorite.issuer = $0.nonEmpty }, prompt: Text("Alle")).multilineTextAlignment(.trailing).autocorrectionDisabled()
            }
        }
        .navigationTitle(favorite.name).navigationBarTitleDisplayMode(.inline)
        .onChange(of: name) { if let name = name.trimmingCharacters(in: .whitespaces).nonEmpty { favorite.name = name } }
        .onChange(of: favorite) { library.update(favorite) }
    }
}
