import SwiftUI

/// Seiten prüfen, Name und Ziel bestätigen, sichern.
struct ReviewView: View {
    @Bindable var session: ScanSession
    /// Meldet geöffnete Unteransichten, damit darunter keine Meldung erscheint.
    @Binding var isBusy: Bool
    /// Ohne Dokumentenliste daneben: Aufgeklappt trennt der Falz die Seiten von den Angaben.
    var fillsScreen = false
    /// Blendet die Karte mit den Angaben aus; der Anfangswert kommt von außen.
    @State var isMinimized = false
    let addPage: () -> Void
    let didSave: () -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.toolbarVerticalEdge) private var toolbarEdge
    @State private var drag: CGFloat = 0
    @State private var croppedPage: ScanPage?
    @State private var selects = false
    @State private var asksForDeletion = false
    @State private var saves = 0

    var body: some View {
        content
        .toolbar { toolbarTools }
        .background(Color.page.ignoresSafeArea())
        // Getippt wird nur in Dialogen; ohne das schiebt deren Tastatur die Karte unter die senkrechte Systemleiste.
        .ignoresSafeArea(.keyboard)
        .fullScreenCover(item: $croppedPage) { CropView(session: session, page: $0) }
        .fullScreenCover(isPresented: $selects) { SelectionView(session: session) }
        .sensoryFeedback(.success, trigger: saves)
        .onChange(of: croppedPage != nil || selects || asksForDeletion) { isBusy = croppedPage != nil || selects || asksForDeletion }
        .task {
            // Die Seitenleiste springt nur bei einer Änderung an die Stelle, nicht beim ersten Aufbau.
            let id = session.currentID
            session.currentID = nil
            await Task.yield()
            session.currentID = id ?? session.pages.first?.id
        }
        .onDisappear { isBusy = false }
    }

    @ViewBuilder private var content: some View {
        if fillsScreen, sizeClass == .regular {
            ArrangementView {
                pages(showsHandle: false).padding(.bottom, 14)
            } secondary: {
                VStack(spacing: 14) {
                    if usesToolbar { PageGrid(session: session, addPage: addPage) }
                    SaveCard(session: session, isBusy: $isBusy, asksForDeletion: $asksForDeletion, minimize: nil, save: save)
                        .ignoresSafeArea(.container, edges: usesToolbar ? .trailing : [])
                }
                .padding(.top, usesToolbar ? 0 : 14).frame(maxHeight: .infinity, alignment: .bottom)
            }
            .arrangementViewStyle(.split.axes([.horizontal, .vertical]))
        } else {
            let sideBySide = verticalSizeClass == .compact
            let layout = sideBySide ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 0)) : AnyLayout(VStackLayout(spacing: 14))
            layout {
                pages(showsHandle: isMinimized && !sideBySide)
                if !isMinimized || sideBySide {
                    SaveCard(session: session, isBusy: $isBusy, asksForDeletion: $asksForDeletion, minimize: sideBySide ? nil : { minimize() }, save: save)
                        .offset(y: drag)
                        .gesture(DragGesture(minimumDistance: 12).onChanged { if !sideBySide { drag = max($0.translation.height, 0) } }.onEnded { value in
                            if !sideBySide, value.translation.height > 60 || value.predictedEndTranslation.height > 160 { minimize() } else { withAnimation(.snappy) { drag = 0 } }
                        })
                        .transition(.move(edge: .bottom))
                        // Aufgeklappt liegt links die Dokumentenliste im Sicherheitsbereich.
                        .ignoresSafeArea(.container, edges: !usesToolbar || sideBySide ? [] : sizeClass == .regular ? .trailing : .horizontal)
                }
            }
        }
    }

    private func pages(showsHandle: Bool) -> some View {
        VStack(spacing: 14) {
            carousel.overlay(alignment: .topTrailing) {
                // Im Vollbild steht der Knopf als Kachel in der Seitenübersicht.
                if usesToolbar, !fillsScreen || sizeClass != .regular { GlassButton(title: "Weitere Seite", symbol: "plus.viewfinder", action: addPage).foregroundStyle(.tint).padding(8).disabled(session.pages.isEmpty) }
            }
            .overlay { if session.pages.isEmpty { ProgressView() } }
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    if !session.matches.isEmpty { matchCounter }
                    if session.matches.isEmpty || session.pages.count > 1 { pageCount }
                }
                if !usesToolbar { tools }
                if showsHandle {
                    Button { open() } label: { Handle().frame(maxWidth: .infinity, minHeight: 24).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Angaben einblenden")
                }
            }
            .contentShape(.rect)
            // Gilt für den ganzen Bereich, denn auf dem iPhone Duo stehen die Werkzeuge in der Systemleiste.
            .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { if isMinimized, $0.translation.height < -30 || $0.predictedEndTranslation.height < -100 { open() } })
        }
    }

    /// Ab zwei Seiten öffnet die Seitenzahl die Übersicht zum Auswählen.
    @ViewBuilder private var pageCount: some View {
        let number = session.currentIndex + 1, total = session.pages.count
        // Neben dem Trefferzähler bleibt nur Platz für die Zahlen.
        let count = (session.matches.isEmpty ? Text("Seite \(number) von \(total)") : Text(verbatim: "\(number)/\(total)")).accessibilityLabel("Seite \(number) von \(total)").font(.footnote.weight(.medium)).foregroundStyle(.secondary).monospacedDigit()
        if session.pages.count > 1 {
            Button { selects = true } label: {
                HStack(spacing: 8) {
                    count
                    Image(systemName: "square.grid.2x2").font(.subheadline.weight(.medium)).foregroundStyle(.tint)
                }
                .padding(.horizontal, 16).frame(minHeight: 34)
                .glassEffect(.regular.interactive(), in: .capsule)
                .contentShape(Rectangle().inset(by: -5))
            }
            .buttonStyle(.plain).accessibilityHint("Auswählen")
        } else {
            count.opacity(session.pages.isEmpty ? 0 : 1).frame(minHeight: 34)
        }
    }

    /// Zählt die Fundstellen der Suche und springt zwischen ihnen.
    private var matchCounter: some View {
        HStack(spacing: 0) {
            matchButton("Vorheriger Treffer", "chevron.up", forward: false)
            Text("\(session.matchNumber ?? 1) von \(session.matches.count) Treffern").font(.footnote.weight(.medium)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            matchButton("Nächster Treffer", "chevron.down", forward: true)
        }
        .frame(minHeight: 34).glassEffect(.regular.interactive(), in: .capsule)
    }

    private func matchButton(_ title: LocalizedStringKey, _ symbol: String, forward: Bool) -> some View {
        Button { withAnimation { session.showMatch(forward: forward) } } label: {
            Image(systemName: symbol).font(.subheadline.weight(.medium)).foregroundStyle(.tint).frame(width: 44, height: 34).contentShape(Rectangle().inset(by: -5))
        }
        .buttonStyle(.plain).disabled(session.matches.count < 2).accessibilityLabel(title)
    }

    private func minimize() { withAnimation(.snappy) { isMinimized = true; drag = 0 } }
    private func open() { withAnimation(.snappy) { isMinimized = false } }
    private func save() { Task { if await session.save() { saves += 1; didSave() } } }

    private var carousel: some View {
        // Jede Seite nimmt die ganze Breite ein, damit sie vergrößert bis an den Rand reicht.
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(session.pages) { page in
                    Group {
                        if let image = page.preview {
                            ZoomablePage(image: image, isCurrent: page.id == session.currentID, matches: page.matches, currentMatch: session.currentMatch?.page == page.id ? session.currentMatch?.index : nil)
                        } else {
                            PageImage(image: nil).overlay { ProgressView().tint(.gray) }
                                .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                        }
                    }
                    .containerRelativeFrame([.horizontal, .vertical])
                    .accessibilityElement().accessibilityLabel("Seite").accessibilityAddTraits(.isImage)
                }
            }.scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
        .scrollPosition(id: $session.currentID, anchor: .center)
        .clipped()
    }

    private var tools: some View {
        HStack { toolButtons }.disabled(session.pages.isEmpty)
            .padding(.horizontal, 12)
    }

    @ViewBuilder private var toolButtons: some View {
        ToolButton(title: "Zuschneiden", symbol: "crop", action: crop)
        ToolButton(title: "Drehen", symbol: "rotate.right", action: rotate)
        ColorTool(selection: currentPage?.recipe.color, choose: setColor)
        ToolButton(title: "Weitere Seite", symbol: "plus.viewfinder", action: addPage)
    }

    /// Steht die Systemleiste senkrecht am Rand, liegen die Werkzeuge dort.
    @ToolbarContentBuilder private var toolbarTools: some ToolbarContent {
        if usesToolbar { ReviewTools(isEnabled: !session.pages.isEmpty, color: currentPage?.recipe.color, crop: crop, rotate: rotate, setColor: setColor) }
    }

    private var usesToolbar: Bool { toolbarEdge != nil }
    private var currentPage: ScanPage? { session.pages.first { $0.id == session.currentID } }
    private func crop() { croppedPage = currentPage }
    private func rotate() { if let id = session.currentID { session.rotate([id], by: 1) } }
    private func setColor(_ color: PageColor) { if let id = session.currentID { session.setColor([id], color) } }
}

struct ReviewTools: ToolbarContent {
    var isEnabled = true
    var color: PageColor?
    var crop: () -> Void = {}
    var rotate: () -> Void = {}
    var setColor: (PageColor) -> Void = { _ in }

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Zuschneiden", systemImage: "crop", action: crop).disabled(!isEnabled)
            Button("Drehen", systemImage: "rotate.right", action: rotate).disabled(!isEnabled)
            ColorTool(selection: color, isInToolbar: true, choose: setColor).disabled(!isEnabled)
        }
    }
}

/// Alle Seiten über der Karte: Ein Tipp zeigt die Seite groß, die letzte Kachel nimmt eine weitere auf.
private struct PageGrid: View {
    let session: ScanSession
    let addPage: () -> Void

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                    ForEach(Array(session.pages.enumerated()), id: \.element.id) { index, page in tile(page, index + 1) }
                    Button(action: addPage) {
                        RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.18)).aspectRatio(0.707, contentMode: .fit)
                            .overlay { Image(systemName: "plus.viewfinder").font(.title2).foregroundStyle(.tint) }
                    }
                    .buttonStyle(.plain).disabled(session.pages.isEmpty).accessibilityLabel("Weitere Seite")
                }
                .padding(.vertical, 20)
            }
            .scrollIndicators(.hidden)
            // Der Rand liegt außen, sonst schiebt der Sprung zu einer Kachel ihn seitlich weg.
            .padding(.leading, 18).padding(.trailing, 10)
            .task(id: session.currentID) {
                // Beim Öffnen stehen die Kacheln erst nach dem ersten Aufbau.
                guard let id = session.currentID, (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
                withAnimation { reader.scrollTo(id) }
            }
        }
    }

    private func tile(_ page: ScanPage, _ number: Int) -> some View {
        let isCurrent = page.id == session.currentID
        return Button { withAnimation { session.currentID = page.id } } label: {
            PageImage(image: page.preview).clipShape(.rect(cornerRadius: 6))
                .overlay { if page.preview == nil { ProgressView().tint(.gray) } }
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(isCurrent ? Color.accentColor : .black.opacity(0.12), lineWidth: isCurrent ? 3 : 1) }
                .overlay(alignment: .topLeading) {
                    Text(verbatim: "\(number)").font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
                        .frame(minWidth: 20, minHeight: 20).background(isCurrent ? Color.accentColor : .gray, in: .capsule).padding(6)
                }
        }
        .buttonStyle(.plain).accessibilityLabel("Seite \(number) von \(session.pages.count)").accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

private struct SaveCard: View {
    @Bindable var session: ScanSession
    @Binding var isBusy: Bool
    @Binding var asksForDeletion: Bool
    /// Fehlt, wenn die Karte neben den Seiten steht.
    let minimize: (() -> Void)?
    let save: () -> Void
    @Environment(Library.self) private var library
    @Environment(PlusStore.self) private var plus
    @Environment(AppSettings.self) private var settings
    @Environment(\.toolbarVerticalEdge) private var toolbarEdge
    @State private var editsName = false
    @State private var newName = ""
    @State private var editsIssuer = false
    @State private var issuer = ""
    @State private var picksFolder = false
    @State private var showsPlus = false
    @State private var stacksFields = false

    var body: some View {
        // Unter der senkrechten Systemleiste rückt die Karte enger zusammen, damit beide Platz haben.
        VStack(alignment: .leading, spacing: toolbarEdge == nil ? 14 : 8) {
            if let minimize { Button(action: minimize) { Handle().frame(maxWidth: .infinity, minHeight: 16).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Angaben ausblenden") }
            name
            Divider()
            fields
            Divider()
            target
            HStack(spacing: 12) {
                delete
                PrimaryButton(title: "Sichern", isWorking: session.isSaving, action: save).disabled(!session.isReady || session.isSaving)
                share
            }
        }
        .padding(.horizontal, 22).padding(.top, minimize == nil ? 22 : 6).padding(.bottom, 10)
        .background { UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34).fill(Color(.secondarySystemGroupedBackground)).ignoresSafeArea(edges: .bottom) }
        .alert("Dateiname", isPresented: $editsName) {
            TextField("Dateiname", text: $newName).autocorrectionDisabled()
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen") { session.rename(newName) }.disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .alert("Unternehmen", isPresented: $editsIssuer) {
            TextField("Unternehmen", text: $issuer)
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen") { session.setIssuer(issuer) }
        }
        .fileImporter(isPresented: $picksFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result, let favorite = library.addFavorite(folder) { session.setFavorite(favorite.id) }
        }
        .sheet(isPresented: $showsPlus, onDismiss: { if plus.isUnlocked { picksFolder = true } }) { PlusView() }
        .onChange(of: editsIssuer || picksFolder || editsName || showsPlus) { isBusy = editsIssuer || picksFolder || editsName || showsPlus }
    }

    /// Löscht die gerade gezeigte Seite.
    private var delete: some View {
        Button { asksForDeletion = true } label: {
            Image(systemName: "trash").font(.system(size: 18, weight: .medium)).foregroundStyle(.white).frame(width: 46, height: 46)
                .background(GradientButtonStyle.pink, in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain).disabled(session.isSaving || session.pages.isEmpty).accessibilityLabel("Löschen")
        .confirmationDialog(session.deletesDocument(Set([session.currentID].compactMap { $0 })) ? "Dokument löschen?" : "Seite löschen?", isPresented: $asksForDeletion, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { if let id = session.currentID { withAnimation { session.remove([id]) } } }
        }
    }

    @ViewBuilder private var share: some View {
        let icon = GlassIcon(symbol: "square.and.arrow.up")
        if let scan = session.shared, !session.isSaving {
            ShareLink(item: scan, preview: SharePreview(scan.name)) { icon }.buttonStyle(.plain).accessibilityLabel("Teilen")
        } else {
            Button {} label: { icon }.buttonStyle(.plain).disabled(true).opacity(0.45).accessibilityLabel("Teilen")
        }
    }

    private var name: some View {
        Button { newName = session.name; editsName = true } label: {
            HStack {
                Text(session.name.isEmpty ? " " : session.name).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.6).truncationMode(.middle)
                Spacer()
                Image(systemName: "pencil").foregroundStyle(.tint)
            }.contentShape(.rect)
        }.buttonStyle(.plain).accessibilityHint("Dateinamen ändern")
    }

    /// Passen Typ und Unternehmen nicht nebeneinander, steht das Unternehmen darunter.
    /// Entschieden wird im Hintergrund an der gezeichneten Breite: Neben der senkrechten Systemleiste misst das System die Karte schmaler, als es sie zeichnet, und ließe sonst unten eine Lücke.
    private var fields: some View {
        Group {
            if stacksFields { VStack(alignment: .leading, spacing: 10) { type; company } } else { HStack(spacing: 0) { type; Spacer(minLength: 12); company } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { type; company }.onAppear { stacksFields = false }
                Color.clear.onAppear { stacksFields = true }
            }.hidden()
        }
    }

    private var type: some View {
        Menu {
            Picker("Typ", selection: Binding { session.details.type } set: { if let type = $0 { session.setType(type) } }) {
                ForEach(DocumentType.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }.pickerStyle(.inline)
        } label: {
            field(session.details.type?.title ?? String(localized: "Typ"), "doc.text", action: "chevron.up.chevron.down", isSure: session.details.typeIsSure)
        }.fieldCapsule()
    }

    private var company: some View {
        Button { issuer = session.details.issuer ?? ""; editsIssuer = true } label: {
            field(session.details.issuer ?? String(localized: "Unternehmen"), "building.2", action: "pencil", isSure: session.details.issuerIsSure)
        }.fieldCapsule()
    }

    /// `action` zeigt, was ein Tipp öffnet: Pfeil für ein Menü, Stift für eine Eingabe. Unsicher Erkanntes steht in der Akzentfarbe mit Fragezeichen, bis es bestätigt ist.
    private func field(_ title: String, _ symbol: String, action: String, isSure: Bool = true) -> some View {
        let marks = !isSure && session.detailsAreReady
        return HStack(spacing: 8) {
            Label(title, systemImage: symbol).lineLimit(1).foregroundStyle(marks ? Color.accentColor : Color.primary)
            if marks { Image(systemName: "questionmark.circle.fill").font(.footnote).foregroundStyle(Color.accentColor) }
            Image(systemName: action).font(.footnote.weight(.semibold)).foregroundStyle(Color.accentColor)
        }
        .font(.body.weight(.medium))
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(marks ? Text("Unsicher") : Text(verbatim: ""))
    }

    /// Das Ziel ist ein Knopf mit Pfeil; die Dateigröße daneben ist nur eine Angabe.
    private var target: some View {
        HStack(spacing: 12) {
            Menu {
                Picker("Ordner", selection: Binding { session.favoriteID } set: { session.setFavorite($0) }) {
                    Label(defaultTarget, systemImage: settings.usesCloud ? "icloud" : "iphone").tag(UUID?.none)
                    ForEach(library.favorites) { Label($0.name, systemImage: "folder").tag(Optional($0.id)) }
                }.pickerStyle(.inline)
                Button("Favorit hinzufügen", systemImage: "plus") { if plus.allowsFavorite(after: library.favorites.count) { picksFolder = true } else { showsPlus = true } }
            } label: {
                let favorite = library.favorite(session.favoriteID)
                field(favorite?.name ?? defaultTarget, favorite != nil ? "folder.fill" : settings.usesCloud ? "icloud.fill" : "iphone", action: "chevron.up.chevron.down")
            }.fieldCapsule()
            Spacer(minLength: 0)
            Group {
                if let bytes = session.byteCount { Text(verbatim: "PDF · \(bytes.fileSize)").foregroundStyle(.secondary).monospacedDigit() } else { ProgressView() }
            }.fixedSize()
        }.frame(minHeight: 28)
    }

    private var defaultTarget: String { settings.usesCloud ? "iCloud Drive" : String(localized: "Auf meinem iPhone") }
}

private extension View {
    /// Graue Kapsel für antippbare Angaben der Karte.
    func fieldCapsule() -> some View { buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small) }
}

/// Mehrere Seiten auf einmal drehen, umfärben oder löschen.
struct SelectionView: View {
    let session: ScanSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selected: Set<UUID> = []
    @State private var asksForDeletion = false

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let grid = grid(proxy)
                ScrollView {
                    LazyVGrid(columns: grid.columns, alignment: .leading, spacing: 18) {
                        ForEach(Array(session.pages.enumerated()), id: \.element.id) { index, page in cell(page, index + 1) }
                    }.padding(.leading, grid.leading).padding(.trailing, 18).padding(.vertical, 18)
                }
            }
            .background(Color.page)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    ToolButton(title: "Links drehen", symbol: "rotate.left") { session.rotate(selected, by: -1) }
                    ToolButton(title: "Rechts drehen", symbol: "rotate.right") { session.rotate(selected, by: 1) }
                    ColorTool(selection: commonColor) { session.setColor(selected, $0) }
                    ToolButton(title: "Löschen", symbol: "trash") { asksForDeletion = true }
                        .confirmationDialog(session.deletesDocument(selected) ? "Dokument löschen?" : selected.count == 1 ? "Seite löschen?" : "\(selected.count) Seiten löschen?", isPresented: $asksForDeletion, titleVisibility: .visible) {
                            Button("Löschen", role: .destructive) {
                                withAnimation { session.remove(selected); selected = [] }
                                if session.pages.isEmpty { dismiss() }
                            }
                        }
                }
                .disabled(selected.isEmpty).opacity(selected.isEmpty ? 0.4 : 1)
                .padding(.vertical, 10).glassEffect(in: .rect(cornerRadius: 28)).padding(.horizontal, 18).padding(.bottom, 6)
            }
            .navigationTitle("\(selected.count) ausgewählt").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    let all = Set(session.pages.map(\.id))
                    Button("Alle", systemImage: "checklist") { selected = selected == all ? [] : all }.labelStyle(.titleOnly)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Fertig", systemImage: "checkmark") { dismiss() } }
            }
        }
    }

    /// Aufgeklappt zwei gleich breite Spalten auf jeder Seite des vom System gemeldeten Falzes, sonst gleichmäßig verteilt.
    private func grid(_ proxy: GeometryProxy) -> (columns: [GridItem], leading: CGFloat) {
        let fold = proxy.reservedRegions(kind: .division, options: .includeInactive).first { $0.frame.height > $0.frame.width }?.frame
        guard sizeClass == .regular, let fold, fold.minX > 0, fold.maxX < proxy.size.width else {
            return (Array(repeating: GridItem(.flexible(), spacing: 18), count: sizeClass == .regular ? 4 : 2), 18)
        }
        let width = max((min(fold.minX, proxy.size.width - fold.maxX) - 36) / 2, 40)
        return ([18, fold.width, 18, 0].map { GridItem(.fixed(width), spacing: $0) }, fold.minX - 2 * width - 18)
    }

    private var commonColor: PageColor? {
        let colors = Set(session.pages.filter { selected.contains($0.id) }.map(\.recipe.color))
        return colors.count == 1 ? colors.first : nil
    }

    private func cell(_ page: ScanPage, _ number: Int) -> some View {
        let isSelected = selected.contains(page.id)
        return Button { if isSelected { selected.remove(page.id) } else { selected.insert(page.id) } } label: {
            Color.clear.aspectRatio(0.707, contentMode: .fit).overlay {
                PageImage(image: page.preview)
                    .overlay { RoundedRectangle(cornerRadius: 3).stroke(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.black.opacity(0.12)), lineWidth: isSelected ? 4 : 1) }
                    .overlay(alignment: .topLeading) { Text(number, format: .number).font(.footnote.bold()).foregroundStyle(.white).frame(minWidth: 24, minHeight: 24).background(.black.opacity(0.5), in: .circle).padding(8) }
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").font(.title2).symbolRenderingMode(.palette)
                            .foregroundStyle(isSelected ? Color.white : Color.gray.opacity(0.6), Color.accentColor).padding(8)
                    }
            }.contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel("Seite \(number)").accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
