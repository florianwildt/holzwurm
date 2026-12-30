import SwiftUI

/// Seitenbild, das sich mit zwei Fingern oder per Doppeltipp vergrößern lässt.
struct ZoomablePage: UIViewRepresentable {
    let image: UIImage
    /// Beim Weiterblättern geht die Seite in ihre normale Größe zurück.
    let isCurrent: Bool
    /// Gelb markierte Fundstellen der Suche; die aktuelle ist hervorgehoben.
    var matches: [TextMatches.Match] = []
    var currentMatch: Int?

    func makeUIView(context: Context) -> PageZoomView { PageZoomView() }

    func updateUIView(_ view: PageZoomView, context: Context) {
        view.show(image, matches: matches, current: currentMatch)
        if !isCurrent, view.zoomScale > view.minimumZoomScale { view.setZoomScale(view.minimumZoomScale, animated: true) }
    }
}

final class PageZoomView: UIScrollView, UIScrollViewDelegate {
    /// Platz für den Schatten.
    private static let margin = CGSize(width: 12, height: 6)
    private let page = UIImageView()
    private var fittedBounds = CGSize.zero
    private var fittedImage = CGSize.zero
    private var matches: [TextMatches.Match] = []
    private var currentMatch: Int?
    private var marks: [(view: UIImageView, box: CGRect)] = []
    private static let markColor = UIColor(red: 1, green: 0.84, blue: 0.1, alpha: 1)

    init() {
        super.init(frame: .zero)
        delegate = self
        maximumZoomScale = 5
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        backgroundColor = .clear
        page.layer.shadowColor = UIColor.black.cgColor
        page.layer.shadowOpacity = 0.16
        page.layer.shadowRadius = 5
        page.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(page)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ image: UIImage, matches: [TextMatches.Match], current: Int?) {
        let moves = current != currentMatch
        guard page.image !== image || matches != self.matches || moves else { return }
        page.image = image; self.matches = matches; currentMatch = current
        buildMarks()
        setNeedsLayout()
        guard moves, zoomScale > minimumZoomScale, let current, matches.indices.contains(current), let box = matches[current].first else { return }
        scrollRectToVisible(convert(frame(of: box), from: page).insetBy(dx: -40, dy: -40), animated: true)
    }

    private func buildMarks() {
        for mark in marks { mark.view.removeFromSuperview() }
        marks = []
        guard let image = page.image?.cgImage else { return }
        for (number, match) in matches.enumerated() {
            for box in match {
                // Etwas Rand, damit die Schrift nicht an der Kante klebt.
                let box = box.insetBy(dx: -0.004, dy: -0.002).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                guard !box.isNull, let picture = Self.marked(image, box, strength: number == currentMatch ? 1 : 0.4) else { continue }
                let view = UIImageView(image: picture)
                view.layer.shadowColor = UIColor.black.cgColor
                view.layer.shadowOpacity = number == currentMatch ? 0.35 : 0
                view.layer.shadowRadius = 1.5
                view.layer.shadowOffset = CGSize(width: 0, height: 1)
                page.addSubview(view)
                marks.append((view, box))
            }
        }
    }

    /// Färbt den Ausschnitt wie ein Textmarker: Papier wird gelb, Schrift bleibt dunkel.
    private static func marked(_ image: CGImage, _ box: CGRect, strength: CGFloat) -> UIImage? {
        let area = CGRect(x: box.minX * CGFloat(image.width), y: box.minY * CGFloat(image.height), width: box.width * CGFloat(image.width), height: box.height * CGFloat(image.height)).integral
        guard let piece = image.cropping(to: area) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let bounds = CGRect(x: 0, y: 0, width: piece.width, height: piece.height)
        return UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            UIBezierPath(roundedRect: bounds, cornerRadius: min(bounds.width, bounds.height) * 0.2).addClip()
            UIImage(cgImage: piece).draw(in: bounds)
            markColor.withAlphaComponent(strength).setFill()
            context.fill(bounds, blendMode: .multiply)
        }
    }

    private func frame(of box: CGRect) -> CGRect {
        CGRect(x: box.minX * page.bounds.width, y: box.minY * page.bounds.height, width: box.width * page.bounds.width, height: box.height * page.bounds.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fit()
        for mark in marks { mark.view.frame = frame(of: mark.box) }
        page.center = CGPoint(x: max(contentSize.width, bounds.width) / 2, y: max(contentSize.height, bounds.height) / 2)
    }

    /// Passt die Seite neu ein, wenn sich Platz oder Seitenverhältnis ändern. Eine nur schärfere Fassung behält den Zoom.
    private func fit() {
        guard let size = page.image?.size, size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { return }
        let sameShape = fittedImage.height > 0 && abs(size.width / size.height - fittedImage.width / fittedImage.height) < 0.01
        guard !sameShape || bounds.size != fittedBounds else { return }
        fittedBounds = bounds.size; fittedImage = size
        zoomScale = minimumZoomScale
        let scale = min(max(bounds.width - 2 * Self.margin.width, 1) / size.width, max(bounds.height - 2 * Self.margin.height, 1) / size.height)
        page.bounds = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        page.layer.shadowPath = UIBezierPath(rect: page.bounds).cgPath
        contentSize = page.bounds.size
        contentOffset = .zero
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { page }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { setNeedsLayout() }

    @objc private func toggleZoom(_ tap: UITapGestureRecognizer) {
        guard zoomScale <= minimumZoomScale else { return setZoomScale(minimumZoomScale, animated: true) }
        let point = tap.location(in: page), size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
        zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }
}
