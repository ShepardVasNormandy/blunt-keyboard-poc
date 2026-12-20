import UIKit

/// What a swipe leaves behind under the finger. Each style draws itself; the keys only feed it points.
protocol Trail: UIView {
    var colour: UIColor { get set }
    func add(_ point: CGPoint)
    func clear()
}

final class PlainTrail: UIView, Trail {
    var colour = UIColor.systemBlue

    private struct Dot { var at: CGPoint; var time: CFTimeInterval }
    private var dots: [Dot] = []
    private var link: CADisplayLink?
    private static let life: CFTimeInterval = 0.42

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError() }

    func add(_ point: CGPoint) {
        dots.append(Dot(at: point, time: CACurrentMediaTime()))
        if link == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    func clear() {
        dots = []
        stop()
        setNeedsDisplay()
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        dots.removeAll { now - $0.time > Self.life }
        if dots.isEmpty { stop() }
        setNeedsDisplay()
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    override func draw(_ rect: CGRect) {
        guard dots.count > 1, let c = UIGraphicsGetCurrentContext() else { return }
        let now = CACurrentMediaTime()
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.setAlpha(0.85)
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.setStrokeColor(colour.cgColor)
        for i in 1..<dots.count {
            c.setLineWidth(2 + 7 * max(0, 1 - (now - dots[i].time) / Self.life))
            c.move(to: dots[i - 1].at)
            c.addLine(to: dots[i].at)
            c.strokePath()
        }
        c.endTransparencyLayer()
    }
}
