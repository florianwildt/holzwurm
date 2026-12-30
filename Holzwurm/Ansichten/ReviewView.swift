import SwiftUI

/// Seiten prüfen, Name und Ziel bestätigen, sichern.
struct ReviewView: View {
    @Bindable var session: ScanSession
    /// Meldet geöffnete Unteransichten, damit die Kamera daneben ruht.
    @Binding var isBusy: Bool
    /// Ohne Kamera daneben: Aufgeklappt trennt der Falz die Seiten von den Angaben.
    var fillsScreen = false
    let addPage: () -> Void
    let didSave: () -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var isMinimized = false
    @State private var drag: CGFloat = 0
    @State private var croppedPage: ScanPage?
    @State private var selects = false
    @State private var asksForDeletion = false
    @State private var saves = 0

    var body: some View {
        content
        .background(Color.page.ignoresSafeArea())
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
                SaveCard(session: session, isBusy: $isBusy, minimize: nil, save: save).padding(.top, 14).frame(maxHeight: .infinity, alignment: .bottom)
            }
            .arrangementViewStyle(.split.axes([.horizontal, .vertical]))
        } else {
            let sideBySide = verticalSizeClass == .compact
            let layout = sideBySide ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 0)) : AnyLayout(VStackLayout(spacing: 14))
            layout {
                pages(showsHandle: isMinimized && !sideBySide)
                if !isMinimized || sideBySide {
                    SaveCard(session: session, isBusy: $isBusy, minimize: sideBySide ? nil : { minimize() }, save: save)
                        .offset(y: drag)
                        .gesture(DragGesture(minimumDistance: 12).onChanged { if !sideBySide { drag = max($0.translation.height, 0) } }.onEnded { value in
                            if !sideBySide, value.translation.height > 60 || value.predictedEndTranslation.height > 160 { minimize() } else { withAnimation(.snappy) { drag = 0 } }
                        })
                        .transition(.move(edge: .bottom))
                }
            }
        }
    }

    private func pages(showsHandle: Bool) -> some View {
        VStack(spacing: 14) {
            carousel
            ZStack {
                Text("Seite \(session.currentIndex + 1) von \(session.pages.count)").font(.footnote.weight(.medium)).foregroundStyle(.secondary).monospacedDigit()
                HStack { Spacer(); Button("Auswählen") { selects = true }.font(.subheadline.weight(.medium)) }
            }.padding(.horizontal, 22)
            tools
            if showsHandle {
                Button { open() } label: { Handle().frame(maxWidth: .infinity, minHeight: 24).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Angaben einblenden")
            }
        }
    }

    private func minimize() { withAnimation(.snappy) { isMinimized = true; drag = 0 } }
    private func open() { withAnimation(.snappy) { isMinimized = false } }
    private func save() { Task { if await session.save() { saves += 1; didSave() } } }

    private var carousel: some View {
        GeometryReader { proxy in
            let height = max(proxy.size.height - 24, 1), width = max(min(proxy.size.width * (isMinimized ? 0.9 : 0.72), height * 0.707), 1)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 18) {
                    ForEach(session.pages) { page in
                        PageImage(image: page.preview).overlay { if page.preview == nil { ProgressView().tint(.gray) } }
                            .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
                            .frame(width: width, height: height)
                            .accessibilityElement().accessibilityLabel("Seite").accessibilityAddTraits(.isImage)
                    }
                }.scrollTargetLayout().frame(height: proxy.size.height)
            }
            .contentMargins(.horizontal, (proxy.size.width - width) / 2, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
            .scrollPosition(id: $session.currentID, anchor: .center)
            .clipped()
        }
    }

    private var tools: some View {
        HStack {
            ToolButton(title: "Zuschneiden", symbol: "crop") { croppedPage = session.pages.first { $0.id == session.currentID } }
            ToolButton(title: "Drehen", symbol: "rotate.right") { if let id = session.currentID { session.rotate([id], by: 1) } }
            ToolButton(title: "Weitere Seite", symbol: "plus.viewfinder", action: addPage)
            ToolButton(title: "Löschen", symbol: "trash") { asksForDeletion = true }
                .confirmationDialog("Seite löschen?", isPresented: $asksForDeletion, titleVisibility: .visible) {
                    Button("Löschen", role: .destructive) { if let id = session.currentID { withAnimation { session.remove([id]) } } }
                }
        }
        .padding(.horizontal, 12)
        .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { if isMinimized, $0.translation.height < -30 { open() } })
    }
}

private struct SaveCard: View {
    @Bindable var session: ScanSession
    @Binding var isBusy: Bool
    /// Fehlt, wenn die Karte neben den Seiten steht.
    let minimize: (() -> Void)?
    let save: () -> Void
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @FocusState private var editsName: Bool
    @State private var showsNameField = false
    @State private var editsIssuer = false
    @State private var issuer = ""
    @State private var picksFolder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let minimize { Button(action: minimize) { Handle().frame(maxWidth: .infinity, minHeight: 16).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Angaben ausblenden") }
            name
            Divider()
            HStack { type; Spacer(minLength: 12); company }
            Divider()
            target
            HStack(spacing: 12) {
                share
                PrimaryButton(title: "Sichern", isWorking: session.isSaving, action: save).disabled(!session.isReady || session.isSaving)
            }
        }
        .padding(.horizontal, 22).padding(.top, minimize == nil ? 22 : 6).padding(.bottom, 10)
        .background { UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34).fill(Color(.secondarySystemGroupedBackground)).ignoresSafeArea(edges: .bottom) }
        .alert("Unternehmen", isPresented: $editsIssuer) {
            TextField("Unternehmen", text: $issuer)
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen") { session.setIssuer(issuer) }
        }
        .fileImporter(isPresented: $picksFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result, let favorite = library.addFavorite(folder) { session.setFavorite(favorite.id) }
        }
        .onChange(of: editsIssuer || picksFolder || showsNameField) { isBusy = editsIssuer || picksFolder || showsNameField }
        .onChange(of: editsName) { if !editsName { showsNameField = false } }
    }

    @ViewBuilder private var share: some View {
        let icon = GlassIcon(symbol: "square.and.arrow.up")
        if let scan = session.shared, !session.isSaving {
            ShareLink(item: scan, preview: SharePreview(scan.name)) { icon }.buttonStyle(.plain).accessibilityLabel("Teilen")
        } else {
            Button {} label: { icon }.buttonStyle(.plain).disabled(true).opacity(0.45).accessibilityLabel("Teilen")
        }
    }

    @ViewBuilder private var name: some View {
        if showsNameField {
            TextField("Dateiname", text: Binding { session.name } set: { session.rename($0) }).font(.title3.bold()).focused($editsName).submitLabel(.done)
                .autocorrectionDisabled().onAppear { editsName = true }
        } else {
            Button { showsNameField = true } label: {
                HStack {
                    Text(session.name.isEmpty ? " " : session.name).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.6).truncationMode(.middle)
                    Spacer()
                    Image(systemName: "pencil").foregroundStyle(.tint)
                }.contentShape(.rect)
            }.buttonStyle(.plain).accessibilityHint("Dateinamen ändern")
        }
    }

    private var type: some View {
        Menu {
            Picker("Typ", selection: Binding { session.details.type } set: { if let type = $0 { session.setType(type) } }) {
                ForEach(DocumentType.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }.pickerStyle(.inline)
        } label: {
            field(session.details.type?.title ?? String(localized: "Typ"), "doc.text", isSure: session.details.typeIsSure)
        }.buttonStyle(.plain)
    }

    private var company: some View {
        Button { issuer = session.details.issuer ?? ""; editsIssuer = true } label: {
            field(session.details.issuer ?? String(localized: "Unternehmen"), "building.2", isSure: session.details.issuerIsSure)
        }.buttonStyle(.plain)
    }

    /// Unsicher Erkanntes steht in der Akzentfarbe mit Fragezeichen, bis es bestätigt ist.
    private func field(_ title: String, _ symbol: String, isSure: Bool) -> some View {
        let marks = !isSure && session.detailsAreReady
        return HStack(spacing: 6) {
            Label(title, systemImage: symbol).lineLimit(1)
            if marks { Image(systemName: "questionmark.circle.fill").font(.footnote) }
        }
        .foregroundStyle(marks ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary)).frame(minHeight: 28).contentShape(.rect)
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(marks ? Text("Unsicher") : Text(verbatim: ""))
    }

    private var target: some View {
        Menu {
            Picker("Ordner", selection: Binding { session.favoriteID } set: { session.setFavorite($0) }) {
                Label(defaultTarget, systemImage: settings.usesCloud ? "icloud" : "iphone").tag(UUID?.none)
                ForEach(library.favorites) { Label($0.name, systemImage: "folder").tag(Optional($0.id)) }
            }.pickerStyle(.inline)
            Button("Ordner hinzufügen", systemImage: "plus") { picksFolder = true }
        } label: {
            HStack {
                let favorite = library.favorite(session.favoriteID)
                Label(favorite?.name ?? defaultTarget, systemImage: favorite != nil ? "folder.fill" : settings.usesCloud ? "icloud.fill" : "iphone").font(.body.weight(.medium)).lineLimit(1)
                Spacer()
                if let bytes = session.byteCount { Text(verbatim: "PDF · \(bytes.fileSize)").foregroundStyle(.secondary).monospacedDigit().lineLimit(1) } else { ProgressView() }
                Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary)
            }.frame(minHeight: 28).contentShape(.rect)
        }.buttonStyle(.plain)
    }

    private var defaultTarget: String { settings.usesCloud ? "iCloud Drive" : String(localized: "Auf meinem iPhone") }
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
                        .confirmationDialog(selected.count == 1 ? "Seite löschen?" : "\(selected.count) Seiten löschen?", isPresented: $asksForDeletion, titleVisibility: .visible) {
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
