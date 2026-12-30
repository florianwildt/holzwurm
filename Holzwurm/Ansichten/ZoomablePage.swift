import SwiftUI

/// Seitenbild, das sich mit zwei Fingern oder per Doppeltipp vergrößern lässt.
struct ZoomablePage: UIViewRepresentable {
    let image: UIImage
    /// Beim Weiterblättern geht die Seite in ihre normale Größe zurück.
    let isCurrent: Bool

    func makeUIView(context: Context) -> PageZoomView { PageZoomView() }

    func updateUIView(_ view: PageZoomView, context: Context) {
        view.show(image)
        if !isCurrent, view.zoomScale > view.minimumZoomScale { view.setZoomScale(view.minimumZoomScale, animated: true) }
    }
}

final class PageZoomView: UIScrollView, UIScrollViewDelegate {
    /// Platz für den Schatten.
    private static let margin = CGSize(width: 12, height: 6)
    private let page = UIImageView()
    private var fittedBounds = CGSize.zero
    private var fittedImage = CGSize.zero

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

    func show(_ image: UIImage) {
        guard page.image !== image else { return }
        page.image = image
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fit()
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
