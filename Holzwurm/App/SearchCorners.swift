import QuartzCore

/// Vier Eckwinkel, solange die Kamera das oberste Blatt noch sucht. Sie stehen ungefähr um den Fund, atmen leicht und rasten
/// danach an den Ecken des Rahmens ein.
final class SearchCorners: CALayer {
    private let line = CAShapeLayer()
    private var corners: [CGPoint] = []
    private(set) var isSearching = false

    init(color: CGColor) {
        super.init()
        line.strokeColor = color
        line.fillColor = nil
        line.lineWidth = 5; line.lineCap = .round; line.lineJoin = .round
        opacity = 0
        addSublayer(line)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    /// `points`: ungefähre Ecken in Ansichtskoordinaten; nil lässt die Winkel stehen, wo sie sind.
    func search(around points: [CGPoint]?, breathes: Bool) {
        if let points {
            // Der schnelle Fund springt auf Stapeln; die Winkel folgen ihm nur träge.
            corners = isSearching ? zip(corners, matched(points)).map { CGPoint(x: $0.x + ($1.x - $0.x) * 0.2, y: $0.y + ($1.y - $0.y) * 0.2) } : points
        }
        guard corners.count == 4, points != nil || isSearching else { return }
        move(duration: isSearching ? 0.16 : 0)
        guard !isSearching else { return }
        isSearching = true
        opacity = 1
        guard breathes else { return }
        let breath = CABasicAnimation(keyPath: "transform.scale")
        breath.fromValue = 1.02; breath.toValue = 1.09
        breath.duration = 0.55; breath.autoreverses = true; breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        line.add(breath, forKey: "breath")
    }

    /// Die Winkel fahren auf die gefundenen Ecken und gehen dort in den Rahmen über.
    func lock(onto points: [CGPoint]) {
        guard isSearching else { return }
        corners = matched(points)
        let scale = line.presentation()?.value(forKeyPath: "transform.scale") as? CGFloat ?? 1
        line.removeAnimation(forKey: "breath")
        let settle = CABasicAnimation(keyPath: "transform.scale")
        settle.fromValue = scale; settle.toValue = 1; settle.duration = 0.22
        line.add(settle, forKey: "settle")
        move(duration: 0.22)
        fade(after: 0.22)
    }

    func stop() {
        guard isSearching else { return }
        fade(after: 0)
    }

    /// Dieselben Ecken, so gezählt, dass jeder Winkel zur nächstgelegenen fährt.
    private func matched(_ points: [CGPoint]) -> [CGPoint] { Quad(corners: points).aligned(to: Quad(corners: corners)).corners }

    private func fade(after delay: Double) {
        isSearching = false
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0; fade.duration = 0.2
        fade.beginTime = convertTime(CACurrentMediaTime(), from: nil) + delay
        fade.fillMode = .backwards
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        opacity = 0
        CATransaction.commit()
        add(fade, forKey: "fade")
    }

    /// Der Pfad liegt um die Mitte der Ecken, damit das Atmen von dort ausgeht.
    private func move(duration: Double) {
        let center = CGPoint(x: corners.reduce(0) { $0 + $1.x } / 4, y: corners.reduce(0) { $0 + $1.y } / 4), path = Self.path(corners, around: center)
        let start = line.presentation() ?? line, oldPath = start.path, oldPosition = start.position
        removeAnimation(forKey: "fade")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.path = path; line.position = center
        CATransaction.commit()
        guard duration > 0 else { return }
        for (key, value) in [("path", oldPath as Any?), ("position", oldPosition as Any?)] {
            let animation = CABasicAnimation(keyPath: key)
            animation.fromValue = value; animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            line.add(animation, forKey: key)
        }
    }

    private static func path(_ corners: [CGPoint], around center: CGPoint) -> CGPath {
        let path = CGMutablePath(), sides = (0..<4).map { hypot(corners[($0 + 1) % 4].x - corners[$0].x, corners[($0 + 1) % 4].y - corners[$0].y) }
        let leg = min((sides.min() ?? 0) * 0.2, 44)
        for i in 0..<4 {
            let p = corners[i]
            func toward(_ q: CGPoint) -> CGPoint {
                let length = max(hypot(q.x - p.x, q.y - p.y), 1)
                return CGPoint(x: p.x + (q.x - p.x) / length * leg - center.x, y: p.y + (q.y - p.y) / length * leg - center.y)
            }
            path.move(to: toward(corners[(i + 3) % 4]))
            path.addLine(to: CGPoint(x: p.x - center.x, y: p.y - center.y))
            path.addLine(to: toward(corners[(i + 1) % 4]))
        }
        return path
    }
}
