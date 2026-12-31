import PhotosUI
import SwiftUI

struct ScanView: View {
    let session: ScanSession
    let camera: Camera
    /// Unter Sheets und bei verdeckter Ansicht ruht die Kamera, damit die Automatik nichts Ungewolltes aufnimmt.
    let isActive: Bool
    var openDocuments: (() -> Void)?
    var openSettings: (() -> Void)?
    let done: () -> Void
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.toolbarVerticalEdge) private var toolbarEdge
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var picksPhotos = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var isImporting = false
    @State private var isWide = false
    @State private var confirmation: CaptureConfirmation.Moment?

    private struct Learning: Equatable { var isOn: Bool; var count: Int }
    private struct Hiding: Equatable { var number: Int?; var isDuplicate: Bool?; var seesDuplicate: Bool }

    /// Steht die Systemleiste senkrecht am Rand, liegen Zurück, Fotoimport und Einstellungen dort.
    private var usesToolbar: Bool { toolbarEdge != nil }
    private var runs: Bool { isActive && !picksPhotos && !isImporting && scenePhase != .background }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if camera.state == .denied || camera.state == .unavailable { unavailable } else { preview.overlay { CaptureConfirmation(moment: confirmation) }.ignoresSafeArea() }
            if sizeClass == .regular, isWide {
                // Aufgeklappt teilt das System die Bedienung am Falz: links einstellen, rechts auslösen.
                ArrangementView {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) { flash; duplicates }
                        modes.frame(height: 72)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.horizontal, 22).padding(.vertical, 8)
                } secondary: {
                    VStack {
                        HStack { Spacer(); tools }
                        Spacer()
                        trigger
                    }.padding(.horizontal, 22).padding(.vertical, 8)
                }
                .arrangementViewStyle(.split.axes(.horizontal))
                // Halbiert wird der ganze Bildschirm samt Systemleiste, sonst läge der Seitenstapel über dem Falz.
                .ignoresSafeArea(.container, edges: .trailing)
            } else {
                VStack(spacing: 14) {
                    HStack(spacing: 10) { flash; duplicates; Spacer(); tools }
                    Spacer()
                    modes
                    trigger
                }
                .padding(.horizontal, 22).padding(.vertical, 8)
            }
        }
        .environment(\.colorScheme, .dark)
        .toolbar { toolbarButtons }
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar(usesToolbar ? .automatic : .hidden, for: .navigationBar)
        .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: camera.captureCount)
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
        .onChange(of: camera.captureCount) { withAnimation(.snappy(duration: 0.25)) { confirmation = .init(number: camera.captureCount, center: camera.pageCenter) } }
        .task(id: Hiding(number: confirmation?.number, isDuplicate: confirmation?.isDuplicate, seesDuplicate: camera.seesDuplicate)) {
            // Der Hinweis auf ein gescanntes Blatt bleibt, solange es daliegt, und mindestens drei Sekunden; kurze Aussetzer der Erkennung überbrückt er.
            guard let confirmation, !confirmation.isDuplicate || !camera.seesDuplicate else { return }
            let rest = confirmation.isDuplicate ? max(3 - Date.now.timeIntervalSince(confirmation.start), 0.6) : 1.4
            guard (try? await Task.sleep(for: .seconds(rest))) != nil else { return }
            withAnimation(.easeOut(duration: 0.3)) { self.confirmation = nil }
        }
        .onAppear { camera.onPhoto = { session.add($0, report: $1, print: $2) }; camera.sheets = session.sheets; apply() }
        .onDisappear { camera.stop(); confirmation = nil }
        .onChange(of: settings.capturesAutomatically) { apply() }
        .onChange(of: settings.flash) { apply() }
        .onChange(of: settings.avoidsDuplicates) { apply() }
        .onChange(of: camera.seesDuplicate) {
            guard camera.seesDuplicate else { return }
            let start = confirmation.flatMap { $0.isDuplicate ? $0.start : nil } ?? .now
            withAnimation(.snappy(duration: 0.25)) { confirmation = .init(number: camera.captureCount, isDuplicate: true, center: camera.pageCenter, start: start) }
        }
        .task(id: Learning(isOn: runs && settings.capturesAutomatically && settings.avoidsDuplicates, count: session.learnableCount)) {
            if runs, settings.capturesAutomatically, settings.avoidsDuplicates { await session.learnSheets() }
        }
        .photosPicker(isPresented: $picksPhotos, selection: $picked, selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .current)
        .onChange(of: picked) { if !picked.isEmpty { importPhotos() } }
        .task(id: runs) { if runs { await camera.start() } else { camera.stop() } }
    }

    private var flash: some View {
        @Bindable var settings = settings
        return Menu {
            Picker("Blitz", selection: $settings.flash) { ForEach(FlashSetting.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) } }.pickerStyle(.inline)
        } label: { GlassIcon(symbol: settings.flash.symbol) }.buttonStyle(.plain).accessibilityLabel("Blitz").accessibilityValue(Text(settings.flash.title))
    }

    /// Wirkt nur auf die Automatik; von Hand lässt sich jedes Blatt beliebig oft aufnehmen.
    private var duplicates: some View {
        @Bindable var settings = settings
        return Button { settings.avoidsDuplicates.toggle() } label: { GlassIcon(symbol: Self.duplicateSymbol, isOn: settings.avoidsDuplicates && settings.capturesAutomatically) }
            .buttonStyle(.plain).disabled(!settings.capturesAutomatically)
            .accessibilityRepresentation { Toggle("Doppelte Seiten vermeiden", isOn: $settings.avoidsDuplicates).disabled(!settings.capturesAutomatically) }
    }

    fileprivate static let duplicateSymbol = "rectangle.on.rectangle.slash"

    @ViewBuilder private var tools: some View {
        if !usesToolbar {
            GlassButton(title: "Fotos importieren", symbol: "photo.on.rectangle") { picksPhotos = true }
                .opacity(isImporting ? 0 : 1).overlay { if isImporting { ProgressView() } }.disabled(isImporting)
            if let openSettings { GlassButton(title: "Einstellungen", symbol: "slider.horizontal.3", action: openSettings) }
        }
    }

    private var modes: some View {
        @Bindable var settings = settings
        return HStack(spacing: 10) {
            Picker("Auslösung", selection: $settings.capturesAutomatically) { Text("Automatisch").tag(true); Text("Manuell").tag(false) }
                .pickerStyle(.segmented).frame(maxWidth: 210).padding(4).glassEffect()
            Button { settings.color = settings.color == .color ? .blackWhite : .color } label: {
                Label(settings.color.title, systemImage: settings.color == .color ? "circle.lefthalf.filled" : "circle.righthalf.filled").font(.subheadline.weight(.medium))
                    .lineLimit(1).padding(.horizontal, 14).frame(height: 40).contentShape(.capsule).glassEffect(.regular.interactive())
            }.buttonStyle(.plain)
        }
    }

    private var trigger: some View {
        ZStack {
            shutter
            HStack { left; Spacer(); right }
        }
    }

    @ToolbarContentBuilder private var toolbarButtons: some ToolbarContent {
        if usesToolbar {
            if let openDocuments {
                ToolbarItem(placement: .topBarLeading) { Button("Dokumente", systemImage: "chevron.backward", action: openDocuments).tint(.white) }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if isImporting { ProgressView() } else { Button("Fotos importieren", systemImage: "photo.on.rectangle") { picksPhotos = true }.tint(.white) }
                if let openSettings { Button("Einstellungen", systemImage: "slider.horizontal.3", action: openSettings).tint(.white) }
            }
        }
    }

    /// Holt die gewählten Fotos, auch aus iCloud, und geht danach gleich zum Prüfen.
    private func importPhotos() {
        let items = picked
        picked = []; isImporting = true
        Task {
            var photos: [Data] = []
            for item in items { if let data = try? await item.loadTransferable(type: Data.self) { photos.append(data) } }
            await session.leaving?.value
            session.add(photos)
            isImporting = false
            if photos.count < items.count { session.problem = String(localized: "Nicht alle Fotos konnten geladen werden.") }
            if !photos.isEmpty { done() }
        }
    }

    private func apply() { camera.capturesAutomatically = settings.capturesAutomatically; camera.flash = settings.flash; camera.avoidsDuplicates = settings.avoidsDuplicates }

    @ViewBuilder private var preview: some View {
        #if targetEnvironment(simulator)
        SimulatorPreview()
        #else
        CameraPreview(camera: camera, isConfirming: confirmation.map { !$0.isDuplicate } ?? false)
        #endif
    }

    private var unavailable: some View {
        ContentUnavailableView {
            Label(camera.state == .denied ? "Kein Zugriff auf die Kamera" : "Kamera nicht verfügbar", systemImage: "camera")
        } actions: {
            if camera.state == .denied, let url = URL(string: UIApplication.openSettingsURLString) { Link("Einstellungen öffnen", destination: url).buttonStyle(.glassProminent) }
        }
    }

    private var shutter: some View {
        Button(action: camera.capture) {
            Circle().fill(.white).frame(width: 62, height: 62).padding(5).overlay { Circle().stroke(.white, lineWidth: 4) }
                .overlay {
                    if settings.capturesAutomatically {
                        Circle().trim(from: 0, to: camera.progress).stroke(.tint, style: .init(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90)).padding(1)
                            .animation(.linear(duration: 0.12), value: camera.progress)
                    }
                }
                .opacity(camera.isCapturing ? 0.6 : 1)
        }
        .buttonStyle(.plain).disabled(camera.state != .running).accessibilityLabel("Aufnehmen")
    }

    @ViewBuilder private var left: some View {
        if session.pages.isEmpty {
            if let openDocuments { GlassButton(title: "Dokumente", symbol: "folder", action: openDocuments) }
        } else {
            Button(action: done) { stack }.buttonStyle(.plain)
                .accessibilityLabel(session.pages.count == 1 ? "1 Seite" : "\(session.pages.count) Seiten")
        }
    }

    @ViewBuilder private var right: some View {
        if !session.pages.isEmpty { Button("Fertig", action: done).font(.headline).buttonStyle(.glassProminent).controlSize(.large) }
    }

    private var stack: some View {
        ZStack {
            if session.pages.count > 1 { PageImage(image: session.pages[session.pages.count - 2].preview).frame(width: 40, height: 50).rotationEffect(.degrees(-7)) }
            PageImage(image: session.pages.last?.preview).frame(width: 40, height: 50).rotationEffect(.degrees(3))
        }
        .shadow(radius: 3).frame(width: 56, height: 56)
        .overlay(alignment: .topTrailing) {
            Text(session.pages.count, format: .number).font(.caption.bold()).foregroundStyle(.white).padding(.horizontal, 5).frame(minWidth: 22, minHeight: 22).background(.tint, in: .capsule)
        }
        .animation(.snappy, value: session.pages.count)
    }
}

/// Haken auf der aufgenommenen Seite; ab jetzt prüft die App Ecken, Licht und Ausrichtung im Hintergrund. Bei einem schon
/// gescannten Blatt steht hier der Hinweis darauf.
private struct CaptureConfirmation: View {
    struct Moment: Equatable {
        var number: Int
        /// Das Blatt ist schon gescannt und wurde deshalb nicht aufgenommen.
        var isDuplicate = false
        var center: CGPoint?
        var start = Date.now
    }
    let moment: Moment?
    @State private var size = CGSize(width: 240, height: 110)

    var body: some View {
        GeometryReader { proxy in
            if let moment {
                let text: LocalizedStringResource = moment.isDuplicate ? "Blatt schon gescannt" : "Wird automatisch optimiert"
                VStack(spacing: 12) {
                    Image(systemName: moment.isDuplicate ? ScanView.duplicateSymbol : "checkmark").font(.system(size: moment.isDuplicate ? 25 : 29, weight: moment.isDuplicate ? .semibold : .bold))
                        .foregroundStyle(.white).frame(width: 64, height: 64).background(moment.isDuplicate ? AnyShapeStyle(.black.opacity(0.62)) : AnyShapeStyle(.tint), in: .circle)
                    Text(text).font(.subheadline.weight(.medium)).foregroundStyle(.white).multilineTextAlignment(.center)
                        .padding(.horizontal, 14).padding(.vertical, 7).background(.black.opacity(moment.isDuplicate ? 0.62 : 0.55), in: .capsule)
                }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .position(place(moment.center, in: proxy))
                .id(moment.isDuplicate)
                .transition(.opacity)
                .accessibilityElement(children: .combine)
                .onAppear { AccessibilityNotification.Announcement(String(localized: text)).post() }
            }
        }
        .allowsHitTesting(false)
    }

    /// Mitte der Seite, aber ganz im Bild und nie über dem Falz.
    private func place(_ center: CGPoint?, in proxy: GeometryProxy) -> CGPoint {
        var area = CGRect(origin: .zero, size: proxy.size)
        let center = center ?? CGPoint(x: area.midX, y: area.midY)
        for fold in proxy.reservedRegions(kind: .division, options: .includeInactive).map(\.frame) where fold.intersects(area) {
            if fold.height > fold.width {
                area = center.x < fold.midX ? CGRect(x: area.minX, y: area.minY, width: fold.minX - area.minX, height: area.height) : CGRect(x: fold.maxX, y: area.minY, width: area.maxX - fold.maxX, height: area.height)
            } else {
                area = center.y < fold.midY ? CGRect(x: area.minX, y: area.minY, width: area.width, height: fold.minY - area.minY) : CGRect(x: area.minX, y: fold.maxY, width: area.width, height: area.maxY - fold.maxY)
            }
        }
        func fitted(_ value: CGFloat, _ from: CGFloat, _ to: CGFloat, _ length: CGFloat) -> CGFloat {
            let margin = length / 2 + 16
            return to - from > 2 * margin ? min(max(value, from + margin), to - margin) : (from + to) / 2
        }
        return CGPoint(x: fitted(center.x, area.minX, area.maxX, size.width), y: fitted(center.y, area.minY, area.maxY, size.height))
    }
}

extension FlashSetting {
    var title: LocalizedStringKey { switch self { case .auto: "Automatisch"; case .on: "Ein"; case .off: "Aus" } }
    var symbol: String { switch self { case .auto: "bolt.badge.automatic"; case .on: "bolt.fill"; case .off: "bolt.slash" } }
}

#if targetEnvironment(simulator)
/// Der Simulator hat keine Kamera: Beispielfoto mit Rahmen.
private struct SimulatorPreview: View {
    @State private var image: UIImage?
    var body: some View {
        Color.black.overlay {
            if let image {
                Image(uiImage: image).resizable().scaledToFill().overlay {
                    GeometryReader { proxy in
                        let outline = Path { path in
                            path.addLines([(0.17, 0.2), (0.79, 0.17), (0.88, 0.83), (0.13, 0.86)].map { CGPoint(x: $0.0 * proxy.size.width, y: $0.1 * proxy.size.height) })
                            path.closeSubpath()
                        }
                        outline.fill(.tint.opacity(0.14)); outline.stroke(.tint, lineWidth: 3)
                    }
                }
            }
        }
        .clipped()
        .task { image = await Task.detached { UIImage(cgImage: ImageTools.scaled(SampleScene.photo(), maxDimension: 1600)) }.value }
    }
}
#endif
