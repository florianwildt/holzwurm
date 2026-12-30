import SwiftUI

@main struct HolzwurmApp: App {
    @State private var settings: AppSettings
    @State private var library: Library
    @State private var session: ScanSession
    @State private var camera = Camera()

    init() {
        let settings = AppSettings(), library = Library(settings: settings)
        _settings = State(initialValue: settings)
        _library = State(initialValue: library)
        _session = State(initialValue: ScanSession(settings: settings, library: library))
    }

    var body: some Scene {
        WindowGroup {
            RootView(session: session, camera: camera)
                .environment(settings).environment(library)
                .tint(Color.accentColor)
        }
    }
}

/// Start ist immer die Kamera. Aufgeklappt liegt die Prüfung daneben, sonst folgt sie nach „Fertig“.
struct RootView: View {
    let session: ScanSession
    let camera: Camera
    @Environment(AppSettings.self) private var settings
    @Environment(Library.self) private var library
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsReview = false
    @State private var showsSettings = false
    @State private var showsDocuments = false
    @State private var openedDocument: UUID?
    @State private var reviewIsBusy = false
    @State private var isWide = false
    @State private var isEditing = false
    @State private var isReceiving = false

    private var isCovered: Bool { showsSettings || showsDocuments || reviewIsBusy }

    var body: some View {
        content
            .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
            .sheet(isPresented: $showsSettings) { SettingsView() }
            .fullScreenCover(isPresented: $showsDocuments, onDismiss: { openedDocument = nil }) { DocumentsView(camera: camera, selection: openedDocument, isEditing: $isEditing).id(openedDocument) }
            .problemAlert(Binding { isCovered ? nil : session.problem ?? library.problem } set: { _ in session.problem = nil; library.problem = nil })
            .onChange(of: settings.compression) { session.work() }
            .onChange(of: session.pages.isEmpty) { if session.pages.isEmpty { showsReview = false } }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await receive()
                await library.reconcile()
                await library.export()
                await library.exportOriginals()
            }
    }

    /// Holt ab, was über das Teilen-Menü kam: Fotos werden Seiten des laufenden Scans, PDFs kommen unverändert zu den Dokumenten.
    private func receive() async {
        guard !isReceiving else { return }
        isReceiving = true
        defer { isReceiving = false }
        let items = await Task.detached { Inbox.items() }.value
        guard !items.isEmpty else { return }
        var firstPage: UUID?, document: UUID?
        for item in items {
            if !item.isPDF { let page = session.add(moving: item.url); firstPage = firstPage ?? page; continue }
            do {
                if let entry = try await library.adopt(item.url, name: item.name) { document = entry.id } else { library.problem = String(localized: "„\(item.name)“ ist nicht lesbar.") }
                try? FileManager.default.removeItem(at: item.url)
            } catch { library.problem = error.localizedDescription }
        }
        await Task.detached { Inbox.cleanUp() }.value
        if let firstPage { session.currentID = firstPage; showsReview = true }
        guard !isEditing, firstPage != nil || document != nil else { return }
        showsSettings = false
        if firstPage != nil { showsDocuments = false } else { openedDocument = document; showsDocuments = true }
    }

    @ViewBuilder private var content: some View {
        if showsDocuments {
            // Die Dokumente brauchen die Kamera selbst, um Seiten zu ergänzen.
            Color.page.ignoresSafeArea()
        } else if sizeClass == .regular, isWide {
            ArrangementView {
                scanner(done: nil)
            } secondary: {
                if session.pages.isEmpty { recentDocuments } else { ReviewView(session: session, isBusy: $reviewIsBusy, addPage: camera.capture) {} }
            }
            .arrangementViewStyle(.split.axes(.horizontal))
            .background(Color.page.ignoresSafeArea())
        } else if showsReview, !session.pages.isEmpty {
            ReviewView(session: session, isBusy: $reviewIsBusy, fillsScreen: true, addPage: { showsReview = false }) { showsReview = false }
        } else {
            scanner { showsReview = true }
        }
    }

    private func scanner(done: (() -> Void)?) -> some View {
        ScanView(session: session, camera: camera, isActive: !isCovered, openDocuments: { showsDocuments = true }, openSettings: { showsSettings = true }, done: done)
    }

    private var recentDocuments: some View {
        List {
            if !library.entries.isEmpty {
                Section("Dokumente") {
                    ForEach(library.entries.prefix(30)) { entry in
                        Button { openedDocument = entry.id; showsDocuments = true } label: { DocumentRow(result: SearchResult(entry: entry), words: []) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.insetGrouped).safeAreaPadding(.leading).scrollContentBackground(.hidden)
    }
}
