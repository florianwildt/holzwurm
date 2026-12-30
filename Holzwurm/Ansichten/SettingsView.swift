import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var picksFolder = false
    @State private var sample: Sample?

    private struct Sample { var key: Key; var image: UIImage; var bytes: Int }
    private struct Key: Equatable { var compression: Compression; var color: PageColor }

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section("Standardfarbe") {
                    Picker("Standardfarbe", selection: $settings.color) { ForEach(PageColor.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                }
                Section("Komprimierung") {
                    Color.white.frame(height: 130).overlay {
                        if let sample { GeometryReader { proxy in Image(uiImage: sample.image).resizable().frame(width: proxy.size.width * 1.12, height: proxy.size.width * 1.12 * sample.image.size.height / sample.image.size.width).offset(x: -proxy.size.width * 0.06, y: -proxy.size.width * 0.66) } }
                    }.clipShape(.rect(cornerRadius: 12)).accessibilityHidden(true)
                    HStack(alignment: .firstTextBaseline) {
                        Text(settings.compression.title).font(.headline)
                        Spacer()
                        if let sample { Text("≈ \(sample.bytes.fileSize) pro Seite").foregroundStyle(.secondary).monospacedDigit() }
                    }
                    Slider(value: Binding { Double(settings.compression.rawValue) } set: { settings.compression = Compression(rawValue: Int($0.rounded())) ?? .balanced }, in: 0...3, step: 1) { Text("Komprimierung") }
                        minimumValueLabel: { Text("Klein") } maximumValueLabel: { Text("Scharf") }
                }
                Section("Ablage") {
                    Toggle(isOn: $settings.copiesToCloud) { Label { Text(verbatim: "iCloud Drive") } icon: { Image(systemName: "icloud") } }.disabled(!AppSettings.cloudIsAvailable)
                    Toggle(isOn: $settings.keepsOriginals) { Label("Originale speichern", systemImage: "photo.on.rectangle") }
                    ForEach(library.favorites) { favorite in
                        NavigationLink { FavoriteView(favorite: favorite) } label: { LabeledContent { Text(favorite.rule) } label: { Label(favorite.name, systemImage: "folder") } }
                    }.onDelete(perform: library.removeFavorites)
                    Button("Ordner hinzufügen", systemImage: "plus") { picksFolder = true }
                }
                Section("Scannen") { Toggle("Umgeknickte Ecken füllen", isOn: $settings.fillsCorners) }
            }
            .navigationTitle("Einstellungen")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig", systemImage: "checkmark") { dismiss() } } }
            .fileImporter(isPresented: $picksFolder, allowedContentTypes: [.folder]) { if case .success(let folder) = $0 { _ = library.addFavorite(folder) } }
        }
        .problemAlert(Binding { library.problem } set: { library.problem = $0 })
        .task(id: Key(compression: settings.compression, color: settings.color)) {
            let key = Key(compression: settings.compression, color: settings.color)
            let result = await Task.detached(priority: .userInitiated) { () -> (UIImage, Int)? in
                guard let page = PageProcessor.finish(SamplePage.image, color: key.color, compression: key.compression, lines: []), let image = UIImage(data: page.jpeg) else { return nil }
                return (image, page.jpeg.count)
            }.value
            guard !Task.isCancelled, let result else { return }
            sample = Sample(key: key, image: result.0, bytes: result.1)
        }
    }
}

/// Einmal wie ein echter Scan aufbereitete Beispielseite.
private enum SamplePage {
    static let image = PageProcessor.render(SampleScene.photo(), PageRecipe(quad: Quad(corners: [CGPoint(x: 0.17, y: 0.2), CGPoint(x: 0.79, y: 0.17), CGPoint(x: 0.88, y: 0.83), CGPoint(x: 0.13, y: 0.86)])))
}

extension Compression {
    var title: LocalizedStringKey { switch self { case .small: "Klein"; case .balanced: "Ausgewogen"; case .sharp: "Scharf"; case .maximum: "Sehr scharf" } }
}

private extension Favorite {
    var rule: String { [type?.title, issuer?.nonEmpty].compactMap { $0 }.joined(separator: " · ") }
}

private struct FavoriteView: View {
    @State var favorite: Favorite
    @Environment(Library.self) private var library

    var body: some View {
        Form {
            Picker("Typ", selection: $favorite.type) {
                Text("Keiner").tag(DocumentType?.none)
                ForEach(DocumentType.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
            LabeledContent("Unternehmen") {
                TextField("Unternehmen", text: Binding { favorite.issuer ?? "" } set: { favorite.issuer = $0.nonEmpty }, prompt: Text("Alle")).multilineTextAlignment(.trailing).autocorrectionDisabled()
            }
        }
        .navigationTitle(favorite.name).navigationBarTitleDisplayMode(.inline)
        .onChange(of: favorite) { library.update(favorite) }
    }
}
