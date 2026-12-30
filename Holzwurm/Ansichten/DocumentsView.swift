import PDFKit
import SwiftUI

struct DocumentsView: View {
    let camera: Camera
    @State var selection: UUID?
    /// Meldet ein geöffnetes Dokument in Bearbeitung, damit geteilte Dateien es nicht schließen.
    @Binding var isEditing: Bool
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [SearchResult] = []
    @State private var resultsAreReady = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var renamed: DocumentEntry?
    @State private var newName = ""
    @State private var deleted: DocumentEntry?
    @State private var edited: DocumentEntry?

    private struct Search: Equatable { var query: String; var entries: [DocumentEntry] }
    private var words: [String] { TextSearch.words(query) }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section {
                    ForEach(results) { result in
                        NavigationLink(value: result.id) { DocumentRow(result: result, words: words) }
                            .swipeActions { Button("Löschen", systemImage: "trash") { deleted = result.entry }.tint(.red) }
                            .contextMenu { actions(result.entry) }
                    }
                } header: { if !words.isEmpty, !results.isEmpty { Text("\(results.count) Treffer") } }
            }
            // Neben dem Dokument behält die Spalte ihr Systemaussehen.
            .scrollContentBackground(sizeClass == .compact ? .hidden : .automatic)
            .background { if sizeClass == .compact { Color.page.ignoresSafeArea() } }
            .overlay {
                if resultsAreReady, results.isEmpty { if words.isEmpty { ContentUnavailableView("Keine Dokumente", systemImage: "doc.text") } else { ContentUnavailableView.search(text: query) } }
            }
            .navigationTitle("Dokumente")
            .searchable(text: $query, prompt: "Name oder Inhalt")
            .toolbar { ToolbarItem(placement: .primaryAction) { Button("Scannen", systemImage: "viewfinder") { dismiss() } } }
            .navigationSplitViewColumnWidth(min: 260, ideal: 340, max: 480)
        } detail: {
            if let entry = library.entries.first(where: { $0.id == selection }) { detail(entry) } else { Color.page.ignoresSafeArea() }
        }
        .task(id: Search(query: query, entries: library.entries)) {
            // Beim Tippen kurz warten, damit nur der letzte Stand sucht.
            if resultsAreReady, !query.isEmpty { try? await Task.sleep(for: .milliseconds(80)) }
            guard !Task.isCancelled else { return }
            let found = await library.search(query)
            guard !Task.isCancelled else { return }
            results = found; resultsAreReady = true
        }
        .alert("Umbenennen", isPresented: Binding { renamed != nil } set: { if !$0 { renamed = nil } }, presenting: renamed) { entry in
            TextField("Dateiname", text: $newName)
            Button("Abbrechen", role: .cancel) {}
            Button("Umbenennen") { let name = newName; Task { await library.rename(entry, to: name) } }.disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .alert("Dokument löschen?", isPresented: Binding { deleted != nil } set: { if !$0 { deleted = nil } }, presenting: deleted) { entry in
            Button("Abbrechen", role: .cancel) {}
            Button("Löschen", role: .destructive) { if selection == entry.id { selection = nil }; Task { await library.delete(entry) } }
        } message: { Text($0.name) }
        .onChange(of: edited != nil) { isEditing = edited != nil }
        .fullScreenCover(item: $edited) { EditView(entry: $0, camera: camera) }
        .problemAlert(Binding { edited == nil ? library.problem : nil } set: { library.problem = $0 })
    }

    @ViewBuilder private func actions(_ entry: DocumentEntry) -> some View {
        ShareLink(item: entry.url) { Label("Teilen", systemImage: "square.and.arrow.up") }
        Button("Bearbeiten", systemImage: "crop") { edited = entry }
        Button("Umbenennen", systemImage: "pencil") { newName = entry.name; renamed = entry }
        Button("Löschen", systemImage: "trash", role: .destructive) { deleted = entry }
    }

    private func detail(_ entry: DocumentEntry) -> some View {
        PDFViewer(url: entry.url, words: words).id("\(entry.id)-\(entry.byteCount)-\(entry.fileName)")
            .ignoresSafeArea(edges: .bottom).background(Color.page.ignoresSafeArea())
            .navigationTitle(entry.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    ShareLink(item: entry.url) { Label("Teilen", systemImage: "square.and.arrow.up") }
                    Button("Bearbeiten", systemImage: "crop") { edited = entry }
                }
                ToolbarItemGroup(placement: .secondaryAction) {
                    Button("Umbenennen", systemImage: "pencil") { newName = entry.name; renamed = entry }
                    Button("Löschen", systemImage: "trash", role: .destructive) { deleted = entry }
                }
            }
    }
}

struct DocumentRow: View {
    let result: SearchResult
    let words: [String]
    @Environment(Library.self) private var library
    @State private var image: UIImage?

    var body: some View {
        let entry = result.entry
        HStack(alignment: .top, spacing: 14) {
            PageImage(image: image ?? Thumbnails.cached(entry)).frame(width: 62, height: 88, alignment: .top)
                .overlay { RoundedRectangle(cornerRadius: 2).stroke(.black.opacity(0.12)) }
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title).font(.body.weight(.medium)).lineLimit(1).minimumScaleFactor(0.85)
                Group {
                    if let page = result.hit?.page { Text("\(entry.date.formatted(date: .numeric, time: .omitted)) · Seite \(page)") }
                    else { Text(verbatim: "\(entry.date.formatted(date: .numeric, time: .omitted)) · \(entry.byteCount.fileSize)") }
                }.font(.caption).foregroundStyle(.secondary)
                if let snippet = result.hit?.snippet.nonEmpty { Text(highlighted(snippet)).font(.subheadline).lineLimit(2) }
                if let favorite = library.favorite(entry.favoriteID) {
                    HStack(spacing: 5) { Image(systemName: "folder"); Text(favorite.name) }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .task(id: "\(entry.id)-\(entry.byteCount)") { image = await Thumbnails.load(entry) }
    }

    private func highlighted(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        for word in words {
            var start = result.startIndex
            while start < result.endIndex, let range = result[start...].range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) {
                result[range].foregroundColor = .accentColor
                result[range].inlinePresentationIntent = .stronglyEmphasized
                start = range.upperBound
            }
        }
        return result
    }
}

private struct PDFViewer: UIViewRepresentable {
    let url: URL
    let words: [String]

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.backgroundColor = UIColor(Color.page)
        view.autoScales = true
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        guard context.coordinator.words != words else { return }
        context.coordinator.words = words
        let hits = words.flatMap { view.document?.findString($0, withOptions: [.caseInsensitive, .diacriticInsensitive]) ?? [] }
        for hit in hits { hit.color = UIColor.accent.withAlphaComponent(0.4) }
        view.highlightedSelections = hits.isEmpty ? nil : hits
        if let first = hits.first { DispatchQueue.main.async { view.go(to: first) } }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var words: [String] = [] }
}

/// Gesichertes Dokument nachbearbeiten: zuschneiden, drehen, ergänzen, umbenennen.
private struct EditView: View {
    let camera: Camera
    @State private var session: ScanSession?
    private let entry: DocumentEntry
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var scans = false
    @State private var isBusy = false
    @State private var isWide = false

    /// Aufgeklappt steht die Kamera links neben der Prüfung, sonst füllt sie den Bildschirm.
    private var scansBeside: Bool { sizeClass == .regular && isWide }

    init(entry: DocumentEntry, camera: Camera) { self.entry = entry; self.camera = camera }

    var body: some View {
        NavigationStack {
            Group {
                if let session, !session.pages.isEmpty, scans, scansBeside {
                    ArrangementView {
                        ScanView(session: session, camera: camera, isActive: !isBusy, done: nil)
                    } secondary: {
                        ReviewView(session: session, isBusy: $isBusy, addPage: camera.capture) { dismiss() }
                    }
                    .arrangementViewStyle(.split.axes(.horizontal))
                    .background(Color.page.ignoresSafeArea())
                } else if let session, !session.pages.isEmpty { ReviewView(session: session, isBusy: $isBusy, fillsScreen: true, addPage: { scans = true }) { dismiss() } }
                else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.page) }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { session?.close(); dismiss() } } }
        }
        .onAppear { if session == nil { session = ScanSession(settings: settings, library: library, editing: entry) } }
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
        .fullScreenCover(isPresented: Binding { scans && !scansBeside } set: { if !$0, !scansBeside { scans = false } }) { if let session { ScanView(session: session, camera: camera, isActive: true, done: { scans = false }) } }
        .problemAlert(Binding { session?.problem } set: { session?.problem = $0 })
    }
}
