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
            RootView(session: session, camera: camera, startScreen: settings.startScreen)
                .environment(settings).environment(library)
                .tint(Color.accentColor)
        }
    }
}

/// Start ist je nach Einstellung die Kamera oder die Dokumentenliste. Aufgeklappt liegt die Prüfung daneben, sonst folgt sie nach „Fertig“.
struct RootView: View {
    let session: ScanSession
    let camera: Camera
    @Environment(AppSettings.self) private var settings
    @Environment(Library.self) private var library
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsReview = false
    @State private var showsSettings = false
    @State private var showsDocuments: Bool
    @State private var openedDocument: UUID?
    @State private var searches = false
    @State private var reviewIsBusy = false
    @State private var isWide = false
    @State private var isEditing = false
    @State private var isReceiving = false
    @State private var hasReceived = false

    init(session: ScanSession, camera: Camera, startScreen: StartScreen) {
        self.session = session; self.camera = camera
        _showsDocuments = State(initialValue: startScreen == .documents)
    }

    private var isCovered: Bool { showsSettings || showsDocuments || reviewIsBusy || !session.restored.isEmpty }
    /// Erst nach dem Abholen geteilter Dateien, damit sich die Abfrage nicht mit deren Ansicht überschneidet.
    private var asksToResume: Bool { hasReceived && !session.restored.isEmpty && !showsDocuments && !showsSettings }

    var body: some View {
        content
            .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
            .sheet(isPresented: $showsSettings) { SettingsView() }
            .fullScreenCover(isPresented: $showsDocuments, onDismiss: { openedDocument = nil; searches = false; isEditing = false }) { DocumentsView(camera: camera, scan: session, selection: Set([openedDocument].compactMap(\.self)), searches: searches, isEditing: $isEditing).id(openedDocument) }
            .problemAlert(Binding { isCovered ? nil : session.problem ?? library.problem } set: { _ in session.problem = nil; library.problem = nil })
            .alert("Letzten Scan fortsetzen?", isPresented: Binding { asksToResume } set: { _ in }) {
                Button("Verwerfen", role: .destructive) { session.discardRestored() }
                Button("Fortsetzen", role: .cancel) { session.keepRestored() }
            }
            .onChange(of: settings.compression) { session.work() }
            .onChange(of: session.pages.isEmpty) { if session.pages.isEmpty { showsReview = false } }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await receive()
                await library.reconcile()
                await library.export()
                await library.exportOriginals()
            }
            .task(id: scenePhase) { if scenePhase == .active { await AgeSignal.requestIfRequired() } }
    }

    /// Holt ab, was über das Teilen-Menü kam: Fotos werden Seiten des laufenden Scans, PDFs kommen unverändert zu den Dokumenten.
    private func receive() async {
        guard !isReceiving else { return }
        isReceiving = true
        defer { isReceiving = false; hasReceived = true }
        let items = await Task.detached { Inbox.items() }.value
        guard !items.isEmpty else { return }
        await session.leaving?.value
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
            NavigationStack {
                ArrangementView {
                    scanner(done: nil)
                } secondary: {
                    if session.pages.isEmpty {
                        RecentDocuments(open: { openedDocument = $0; showsDocuments = true }, search: { searches = true; showsDocuments = true }) { showsSettings = true }
                    } else {
                        ReviewView(session: session, isBusy: $reviewIsBusy, addPage: camera.capture, didSave: openLibrary)
                            .toolbar { libraryButton }
                    }
                }
                .arrangementViewStyle(.split.axes(.horizontal))
                .background(Color.page.ignoresSafeArea())
            }
        } else if showsReview, !session.pages.isEmpty {
            NavigationStack {
                ReviewView(session: session, isBusy: $reviewIsBusy, fillsScreen: true, addPage: { showsReview = false }, didSave: openLibrary)
                    .toolbar { libraryButton }.navigationBarTitleDisplayMode(.inline)
            }
        } else {
            NavigationStack { scanner { showsReview = true } }
        }
    }

    /// Zurück zur Bibliothek; der laufende Scan wird dabei gesichert.
    private var libraryButton: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { Button("Dokumente", systemImage: "chevron.backward", action: openLibrary) }
    }

    /// Nach dem Sichern geht es in die Dokumentenliste, nicht zurück zur Kamera. Noch nicht Gesichertes wird im Hintergrund gesichert.
    private func openLibrary() { session.saveOnLeaving(); showsReview = false; openedDocument = nil; showsDocuments = true }

    private func scanner(done: (() -> Void)?) -> some View {
        ScanView(session: session, camera: camera, isActive: !isCovered && session.leaving == nil, openDocuments: openLibrary, openSettings: done == nil ? nil : { showsSettings = true }, done: done)
            .disabled(session.leaving != nil)
    }
}
