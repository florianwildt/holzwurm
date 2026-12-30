import SwiftUI

struct DocumentsView: View {
    let camera: Camera
    /// Der neue Scan; steht oben, solange er noch gesichert wird.
    let scan: ScanSession
    @State var selection: Set<UUID>
    /// Öffnet gleich mit aktivem Suchfeld.
    var searches = false
    @FocusState private var searchIsFocused: Bool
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
    @State private var editMode = EditMode.inactive
    /// Bleibt während des Auswählens neben der Liste offen.
    @State private var opened: UUID?
    @State private var showsSettings = false
    /// Das geöffnete Dokument in Bearbeitung.
    @State private var editor: ScanSession?
    @Environment(AppSettings.self) private var settings

    private struct Search: Equatable { var query: String; var entries: [DocumentEntry]; var sort: DocumentSort }
    private var words: [String] { TextSearch.words(query) }
    private var isSaving: Bool { scan.leaving != nil && !scan.pages.isEmpty }
    private var selects: Bool { editMode.isEditing }
    private var shared: [URL] { selects ? library.entries.filter { selection.contains($0.id) }.map(\.url) : [] }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                if isSaving, words.isEmpty { Section { SavingRow(scan: scan) }.selectionDisabled() }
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
                if resultsAreReady, results.isEmpty, !isSaving || !words.isEmpty { if words.isEmpty { ContentUnavailableView("Keine Dokumente", systemImage: "doc.text") } else { NoResults(query: query) } }
            }
            .environment(\.editMode, $editMode)
            .navigationTitle(selects ? "\(selection.count) ausgewählt" : "Dokumente")
            .animation(.default, value: isSaving)
            .scrollDismissesKeyboard(.immediately)
            .safeAreaBar(edge: .top) { SearchField(query: $query, isFocused: $searchIsFocused).padding(.horizontal).padding(.bottom, 8) }
            // Schwebt über der Liste, weil die Systemleiste keine größeren Knöpfe zulässt.
            .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) { if !searchIsFocused { ScanButton { editor?.saveOnLeaving(); dismiss() } } }
            .task {
                // Das Suchfeld nimmt den Fokus erst nach dem Einblenden an.
                guard searches else { return }
                try? await Task.sleep(for: .milliseconds(600))
                searchIsFocused = true
            }
            .toolbar {
                DocumentTools(selects: selects, canSelect: !results.isEmpty, shared: shared, toggle: toggleSelecting) { showsSettings = true }
            }
            .navigationSplitViewColumnWidth(min: 260, ideal: 340, max: 480)
        } detail: {
            detail
        }
        .task(id: Search(query: query, entries: library.entries, sort: settings.sort)) {
            // Beim Tippen kurz warten, damit nur der letzte Stand sucht.
            if resultsAreReady, !query.isEmpty { try? await Task.sleep(for: .milliseconds(30)) }
            guard !Task.isCancelled else { return }
            let found = await library.search(query)
            let sort = settings.sort
            // Bei Tausenden Treffern dauert der Textvergleich; die Liste bleibt dabei bedienbar.
            let sorted = sort.key == .date ? sort.sorted(found) : await Task.detached(priority: .userInitiated) { sort.sorted(found) }.value
            guard !Task.isCancelled else { return }
            results = sorted; resultsAreReady = true
        }
        .task { await library.buildIndexes() }
        .alert("Umbenennen", isPresented: Binding { renamed != nil } set: { if !$0 { renamed = nil } }, presenting: renamed) { entry in
            TextField("Dateiname", text: $newName)
            Button("Abbrechen", role: .cancel) {}
            Button("Umbenennen") { let name = newName; closeEditor(entry.id); Task { await library.rename(entry, to: name) } }.disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .alert("Dokument löschen?", isPresented: Binding { deleted != nil } set: { if !$0 { deleted = nil } }, presenting: deleted) { entry in
            Button("Abbrechen", role: .cancel) {}
            Button("Löschen", role: .destructive) { if openID == entry.id { editor?.close() }; closeEditor(entry.id); Task { await library.delete(entry) } }
        } message: { Text($0.name) }
        .onChange(of: openID, initial: true) {
            isEditing = openID != nil
            editor?.saveOnLeaving()
            editor = library.entries.first { $0.id == openID }.map { entry in
                ScanSession(settings: settings, library: library, editing: entry, page: results.first { $0.id == entry.id }?.hit?.page ?? 1)
            }
            editor?.search(words)
        }
        .onChange(of: words) { editor?.search(words) }
        .sheet(isPresented: $showsSettings) { SettingsView() }
        .problemAlert(Binding { !showsSettings ? library.problem : nil } set: { library.problem = $0 })
    }

    private func toggleSelecting() {
        withAnimation {
            if selects { editMode = .inactive; selection = opened.map { [$0] } ?? [] } else { opened = selection.first; selection = []; editMode = .active }
        }
    }

    @ViewBuilder private func actions(_ entry: DocumentEntry) -> some View {
        ShareLink(item: entry.url) { Label("Teilen", systemImage: "square.and.arrow.up") }
        Button("Umbenennen", systemImage: "pencil") { newName = entry.name; renamed = entry }
        Button("Löschen", systemImage: "trash", role: .destructive) { deleted = entry }
    }

    private var openID: UUID? { selects ? opened : selection.first }

    /// Sichert Änderungen gleich hier, damit ein folgendes Umbenennen darauf wartet.
    private func closeEditor(_ id: UUID) {
        if openID == id { editor?.saveOnLeaving() }
        selection.remove(id)
        if opened == id { opened = nil }
    }

    @ViewBuilder private var detail: some View {
        if let editor, let id = editor.entry?.id, id == openID, library.entries.contains(where: { $0.id == id }) {
            EditView(session: editor, camera: camera) { closeEditor(id) }.id(ObjectIdentifier(editor))
        } else { EmptyEditor() }
    }
}

/// Großer Kamera-Knopf unten rechts; zugeklappt steht er auf dem iPhone Duo in der Ecke unter der senkrechten Systemleiste.
private struct ScanButton: View {
    let action: () -> Void
    @Environment(\.toolbarVerticalEdge) private var toolbarEdge
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Button(action: action) {
            Image(systemName: "camera.fill").font(.system(size: 26, weight: .medium)).foregroundStyle(.white).frame(width: 68, height: 68)
                .background(LinearGradient(colors: GradientButtonStyle.colors, startPoint: .leading, endPoint: .trailing), in: .circle)
                .shadow(color: .black.opacity(0.18), radius: 8, y: 3).contentShape(.circle)
        }
        .buttonStyle(.plain).accessibilityLabel("Scannen").padding(.horizontal, 22).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .ignoresSafeArea(.container, edges: toolbarEdge != nil && sizeClass == .compact ? .trailing : [])
    }
}

/// Wie `ContentUnavailableView.search(text:)`, dessen Systemtext auf Estnisch, Irisch, Lettisch und Maltesisch nur Englisch ist.
private struct NoResults: View {
    let query: String
    var body: some View {
        ContentUnavailableView("Keine Ergebnisse für „\(query)“", systemImage: "magnifyingglass", description: Text("Überprüfe die Schreibweise oder starte eine neue Suche."))
    }
}

/// Suchfeld mit Sortiermenü; beim Suchen steht dort der Knopf zum Leeren.
private struct SearchField: View {
    @Binding var query: String
    @FocusState.Binding var isFocused: Bool
    @Environment(AppSettings.self) private var settings

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Name oder Inhalt", text: $query).focused($isFocused).submitLabel(.search).autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 34, height: 44).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel("Löschen")
            } else {
                Menu {
                    ForEach(SortKey.allCases, id: \.self) { key in
                        Toggle(isOn: Binding { settings.sort.key == key } set: { _ in settings.sort.choose(key) }) {
                            Text(key.title)
                            if settings.sort.key == key { key.order(isAscending: settings.sort.isAscending) }
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down").font(.system(size: 15, weight: .medium)).foregroundStyle(.tint).frame(width: 34, height: 34)
                        .background(Color(.secondarySystemGroupedBackground), in: .circle).frame(height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel("Sortieren")
            }
        }
        .padding(.leading, 14).padding(.trailing, 5).frame(height: 44)
        .background(Color(.tertiarySystemFill), in: .capsule)
        .contentShape(.capsule).onTapGesture { isFocused = true }
    }
}

private extension SortKey {
    var title: LocalizedStringKey { switch self { case .date: "Datum"; case .name: "Name"; case .type: "Typ"; case .issuer: "Unternehmen"; case .size: "Größe" } }

    func order(isAscending: Bool) -> Text {
        switch self {
        case .date: isAscending ? Text("Älteste zuerst") : Text("Neueste zuerst")
        case .size: isAscending ? Text("Kleinste zuerst") : Text("Größte zuerst")
        case .name, .type, .issuer: Text(verbatim: isAscending ? "A–Z" : "Z–A")
        }
    }
}

/// Platzhalter für den neuen Scan, bis er gesichert in der Liste steht.
private struct SavingRow: View {
    let scan: ScanSession

    var body: some View {
        let done = scan.finishedCount, count = scan.pages.count
        HStack(spacing: 14) {
            PageImage(image: scan.pages.first?.preview).frame(width: 39, height: 55).overlay { RoundedRectangle(cornerRadius: 2).stroke(.black.opacity(0.12)) }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium)).lineLimit(1).minimumScaleFactor(0.85)
                Text("\(done) von \(count) Seiten gesichert").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 0)
            ProgressRing(value: Double(done) / Double(max(count, 1)))
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        [scan.details.type?.title, scan.details.issuer].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? scan.name.nonEmpty ?? String(localized: "Dokument")
    }
}

/// Auswählen, Teilen und Einstellungen; auf dem iPhone Duo stehen sie am rechten Rand.
struct DocumentTools: ToolbarContent {
    let selects: Bool
    let canSelect: Bool
    let shared: [URL]
    let toggle: () -> Void
    let openSettings: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button(selects ? "Fertig" : "Auswählen", systemImage: selects ? "checkmark" : "checkmark.circle", action: toggle).disabled(!selects && !canSelect)
            ShareLink(items: shared) { Label("Teilen", systemImage: "square.and.arrow.up") }.disabled(shared.isEmpty)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) { Button("Einstellungen", systemImage: "slider.horizontal.3", action: openSettings) }
    }
}

/// Aufgeklappt neben der Kamera: die neuesten Dokumente.
struct RecentDocuments: View {
    let open: (UUID) -> Void
    let search: () -> Void
    let openSettings: () -> Void
    @Environment(Library.self) private var library
    @State private var selection: Set<UUID> = []
    @State private var editMode = EditMode.inactive

    private var selects: Bool { editMode.isEditing }

    var body: some View {
        List(selection: Binding { selection } set: { if selects { selection = $0 } else if let id = $0.first { open(id) } }) {
            if !library.entries.isEmpty {
                Section(selects ? "\(selection.count) ausgewählt" : "Dokumente") {
                    ForEach(library.entries.prefix(30)) { DocumentRow(result: SearchResult(entry: $0), words: []).tag($0.id) }
                }
            }
        }
        .environment(\.editMode, $editMode)
        .listStyle(.insetGrouped).safeAreaPadding(.leading).scrollContentBackground(.hidden)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Suchen", systemImage: "magnifyingglass", action: search) }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            DocumentTools(selects: selects, canSelect: !library.entries.isEmpty, shared: selects ? library.entries.filter { selection.contains($0.id) }.map(\.url) : [], toggle: {
                withAnimation { selection = []; editMode = selects ? .inactive : .active }
            }, openSettings: openSettings)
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

/// Ohne geöffnetes Dokument bleiben die Werkzeuge der senkrechten Leiste ausgegraut stehen.
private struct EmptyEditor: View {
    @Environment(\.toolbarVerticalEdge) private var toolbarEdge
    var body: some View {
        Color.page.ignoresSafeArea()
            .toolbar { if toolbarEdge != nil { ReviewTools(isEnabled: false) } }
    }
}

/// Gesichertes Dokument nachbearbeiten: zuschneiden, drehen, ergänzen, umbenennen.
private struct EditView: View {
    let session: ScanSession
    let camera: Camera
    let close: () -> Void
    @State private var scans = false
    /// Schließt den Editor, sobald die Kamera ausgeblendet ist.
    @State private var isFinished = false
    @State private var isBusy = false

    var body: some View {
        // Steht schon vor dem Laden der Seiten, damit beim Hineinschieben weder Inhalt noch Leisten wechseln.
        // Ein gesichertes Dokument zeigt zuerst nur seine Seiten.
        ReviewView(session: session, isBusy: $isBusy, isMinimized: true, addPage: { scans = true }, didSave: finish)
        .navigationBarTitleDisplayMode(.inline)
        // Sind alle Seiten gelöscht oder ist die Datei nicht lesbar, gibt es nichts zu bearbeiten.
        .onChange(of: session.pages.isEmpty) { if session.pages.isEmpty { finish() } }
        .fullScreenCover(isPresented: $scans, onDismiss: { if isFinished { close() } }) {
            AddPagesView(session: session, camera: camera, done: { scans = false }, didSave: finish)
        }
        .problemAlert(Binding { scans ? nil : session.problem } set: { session.problem = $0; if session.pages.isEmpty { close() } })
    }

    private func finish() { if scans { isFinished = true; scans = false } else { close() } }
}

/// Seiten zu einem gesicherten Dokument aufnehmen. Aufgeklappt steht die Kamera neben der Prüfung, sonst füllt sie den Bildschirm.
private struct AddPagesView: View {
    let session: ScanSession
    let camera: Camera
    let done: () -> Void
    let didSave: () -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var isBusy = false
    @State private var isWide = false

    var body: some View {
        Group {
            if sizeClass == .regular, isWide, !session.pages.isEmpty {
                NavigationStack {
                    ArrangementView {
                        ScanView(session: session, camera: camera, isActive: !isBusy, done: nil)
                    } secondary: {
                        ReviewView(session: session, isBusy: $isBusy, addPage: camera.capture, didSave: didSave)
                    }
                    .arrangementViewStyle(.split.axes(.horizontal))
                    .background(Color.page.ignoresSafeArea())
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fertig", systemImage: "chevron.backward", action: done) } }
                }
            } else { NavigationStack { ScanView(session: session, camera: camera, isActive: true, done: done) } }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
        .problemAlert(Binding { session.problem } set: { session.problem = $0 })
    }
}
