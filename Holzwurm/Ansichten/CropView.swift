import AVFoundation
import SwiftUI

/// Zuschneiden am Originalfoto; bei gesicherten Dokumenten am gespeicherten Bild.
struct CropView: View {
    let session: ScanSession
    let page: ScanPage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var original: CGImage?
    @State private var image: UIImage?
    /// Ecken und Bild in der angezeigten Drehung.
    @State private var quad: Quad
    @State private var turns: Int
    @State private var color: PageColor
    @State private var isEdited = false
    @State private var isSearching = false
    @State private var found = 0

    init(session: ScanSession, page: ScanPage) {
        self.session = session; self.page = page
        _quad = State(initialValue: page.recipe.quad.rotated(page.recipe.turns))
        _turns = State(initialValue: page.recipe.turns)
        _color = State(initialValue: page.recipe.color)
    }

    var body: some View {
        NavigationStack {
            Group {
                if sizeClass == .regular {
                    ArrangementView { editor } secondary: { controls.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity) }
                        .arrangementViewStyle(.split.axes([.horizontal, .vertical]))
                } else if verticalSizeClass == .compact {
                    HStack(spacing: 0) { editor; controls.padding(16).frame(maxWidth: .infinity) }
                } else {
                    editor.safeAreaInset(edge: .bottom) { controls.padding(16).glassEffect(in: .rect(cornerRadius: 38)).padding(.horizontal, 14).padding(.bottom, 6) }
                }
            }
            .background(Color(white: 0.09).ignoresSafeArea())
            .navigationTitle("Seite \((session.pages.firstIndex { $0.id == page.id } ?? 0) + 1) von \(session.pages.count)").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig", systemImage: "checkmark") {
                        session.setCrop(page, quad: isEdited ? quad.rotated(-turns) : nil, turns: turns, color: color)
                        dismiss()
                    }.disabled(isSearching)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.success, trigger: found)
        .task {
            let url = page.original, turns = turns
            guard let loaded = await Task.detached(priority: .userInitiated, operation: { ImageTools.load(url, maxDimension: 2400).map { ($0, UIImage(cgImage: ImageTools.rotated($0, quarterTurns: turns))) } }).value else { return }
            original = loaded.0; image = loaded.1
        }
    }

    @ViewBuilder private var editor: some View {
        if let image { QuadEditor(image: image, quad: Binding { quad } set: { quad = $0; isEdited = true }).grayscale(color == .blackWhite ? 1 : 0, keepsTint: true).disabled(isSearching) }
        else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
    }

    private var controls: some View {
        VStack(spacing: 14) {
            HStack {
                ToolButton(title: "Links drehen", symbol: "rotate.left") { rotate(-1) }
                ToolButton(title: "Rechts drehen", symbol: "rotate.right") { rotate(1) }
                ColorTool(selection: color) { color = $0 }
            }.disabled(isSearching || original == nil)
            PrimaryButton(title: "Ecken erkennen", symbol: "viewfinder", isWorking: isSearching, action: search).disabled(isSearching || original == nil)
        }
    }

    private func rotate(_ direction: Int) {
        guard let original else { return }
        turns = (turns + direction + 4) % 4
        quad = quad.rotated(direction)
        image = UIImage(cgImage: ImageTools.rotated(original, quarterTurns: turns))
    }

    private func search() {
        guard let original else { return }
        isSearching = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { await CornerDetector.thorough(original, deep: true) }.value
            withAnimation(.snappy) { quad = (result ?? .full).rotated(turns) }
            isEdited = true; isSearching = false
            if result != nil { found += 1 }
        }
    }
}

private extension QuadEditor {
    /// Nur das Bild wird grau, Rahmen und Griffe bleiben farbig.
    func grayscale(_ amount: Double, keepsTint: Bool) -> QuadEditor { var copy = self; copy.grayscale = amount; return copy }
}

/// Bild mit verschiebbaren Ecken und Seitenlinien; beim Ziehen einer Ecke zeigt eine Lupe die Stelle unter dem Finger.
struct QuadEditor: View {
    let image: UIImage
    @Binding var quad: Quad
    var grayscale = 0.0
    @State private var dragStart: Quad?
    @State private var activeCorner: Int?

    var body: some View {
        GeometryReader { proxy in
            let frame = AVMakeRect(aspectRatio: image.size, insideRect: CGRect(origin: .zero, size: proxy.size))
            ZStack(alignment: .topLeading) {
                Image(uiImage: image).resizable().grayscale(grayscale).frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
                outline(in: frame)
                ForEach(0..<4, id: \.self) { edgeHandle($0, in: frame) }
                ForEach(0..<4, id: \.self) { cornerHandle($0, in: frame) }
                if let activeCorner { loupe(activeCorner, in: frame, width: proxy.size.width) }
            }
        }
        // Raum, damit die Griffe am Bildrand ganz greifbar bleiben.
        .padding(24)
    }

    private func point(_ index: Int, in frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + quad.corners[index].x * frame.width, y: frame.minY + quad.corners[index].y * frame.height)
    }

    /// Umriss mit gewölbten Seitenlinien, so wie die Seite entzerrt wird; über den Bildrand hinaus gibt es nichts zu zeigen.
    private func rim(in frame: CGRect) -> [CGPoint] {
        quad.outline().map { CGPoint(x: frame.minX + min(max($0.x, 0), 1) * frame.width, y: frame.minY + min(max($0.y, 0), 1) * frame.height) }
    }

    private func outline(in frame: CGRect) -> some View {
        let page = Path { path in path.addLines(rim(in: frame)); path.closeSubpath() }
        return ZStack {
            Path { path in path.addRect(frame); path.addPath(page) }.fill(.black.opacity(0.45), style: FillStyle(eoFill: true))
            page.stroke(.tint, lineWidth: 1.5)
        }.allowsHitTesting(false)
    }

    private func cornerHandle(_ index: Int, in frame: CGRect) -> some View {
        Circle().fill(.white).stroke(.tint, lineWidth: 1.5).frame(width: 11, height: 11)
            .frame(width: 48, height: 48).contentShape(.rect)
            .position(point(index, in: frame))
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let start = begin(); activeCorner = index
                move([index], from: start, x: value.translation.width / frame.width, y: value.translation.height / frame.height)
            }.onEnded { _ in dragStart = nil; activeCorner = nil })
            .accessibilityLabel([Text("Ecke oben links"), Text("Ecke oben rechts"), Text("Ecke unten rechts"), Text("Ecke unten links")][index])
    }

    private func edgeHandle(_ index: Int, in frame: CGRect) -> some View {
        // Bei gewölbten Seiten sitzt der Griff auf der Linie und folgt dort ihrer Richtung.
        let line = rim(in: frame), steps = line.count / 4, middle = index * steps + steps / 2
        let a = steps > 1 ? line[middle - 1] : point(index, in: frame), b = steps > 1 ? line[middle + 1] : point((index + 1) % 4, in: frame)
        return Capsule().fill(.white).frame(width: 21, height: 3)
            .rotationEffect(Angle(radians: atan2(b.y - a.y, b.x - a.x)))
            .frame(width: 56, height: 56).contentShape(.rect)
            .position(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let start = begin()
                // Nur der Anteil senkrecht zur Linie zählt, damit sie nicht entlang ihrer selbst verrutscht.
                let p = start.corners[index], q = start.corners[(index + 1) % 4]
                let dx = (q.x - p.x) * frame.width, dy = (q.y - p.y) * frame.height, length = max(hypot(dx, dy), 1)
                let normal = CGPoint(x: -dy / length, y: dx / length)
                let distance = value.translation.width * normal.x + value.translation.height * normal.y
                move([index, (index + 1) % 4], from: start, x: normal.x * distance / frame.width, y: normal.y * distance / frame.height)
            }.onEnded { _ in dragStart = nil })
            .accessibilityLabel([Text("Obere Seitenlinie"), Text("Rechte Seitenlinie"), Text("Untere Seitenlinie"), Text("Linke Seitenlinie")][index])
    }

    private func begin() -> Quad {
        if let dragStart { return dragStart }
        dragStart = quad
        return quad
    }

    private func move(_ corners: [Int], from start: Quad, x: CGFloat, y: CGFloat) {
        var next = start
        for corner in corners { next.corners[corner] = CGPoint(x: min(max(start.corners[corner].x + x, 0), 1), y: min(max(start.corners[corner].y + y, 0), 1)) }
        // Überkreuzte Ecken lassen sich nicht entzerren.
        if next.isConvex, next != quad { quad = next }
    }

    private func loupe(_ index: Int, in frame: CGRect, width: CGFloat) -> some View {
        let zoom: CGFloat = 2.5, size: CGFloat = 116, corner = quad.corners[index]
        // Auf der Gegenseite des Fingers, damit er nichts verdeckt.
        let onLeft = index == 1 || index == 2
        return Color.black
            .overlay(alignment: .topLeading) {
                Image(uiImage: image).resizable().grayscale(grayscale).frame(width: frame.width * zoom, height: frame.height * zoom)
                    .offset(x: size / 2 - corner.x * frame.width * zoom, y: size / 2 - corner.y * frame.height * zoom)
            }
            .frame(width: size, height: size).clipShape(.circle)
            .overlay { Image(systemName: "plus").font(.title3).foregroundStyle(.tint) }
            .overlay { Circle().stroke(.white, lineWidth: 2) }
            .shadow(radius: 6).position(x: onLeft ? size / 2 : width - size / 2, y: size / 2).allowsHitTesting(false)
    }
}
