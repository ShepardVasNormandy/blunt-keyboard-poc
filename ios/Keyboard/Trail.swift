import BluntCore
import UIKit

/// What a swipe leaves behind under the finger. Each style draws itself; the keys only feed it points.
protocol Trail: UIView {
    func style(_ theme: Theme)
    func add(_ point: CGPoint)
    func clear()
}

extension Settings.Trail {
    @MainActor func makeView() -> Trail? {
        switch self {
        case .off: nil
        case .plain: StrokeTrail(ink: .accent)
        case .rainbow: StrokeTrail(ink: .rainbow)
        case .sparkly: SparklyTrail(ink: .accent)
        }
    }
}

/// A stroke that thins and fades with age. Only the area the trail covers is redrawn each frame.
class StrokeTrail: UIView, Trail {
    enum Ink { case accent, rainbow }

    private let ink: Ink
    private var colours: [CGColor] = [UIColor.systemBlue.cgColor]
    private struct Dot { var at: CGPoint; var time: CFTimeInterval; var along: CGFloat }
    private var dots: [Dot] = []
    private var link: CADisplayLink?
    private var painted = CGRect.null
    private var hueStart: CGFloat = 0
    static let life: CFTimeInterval = 0.42
    private static let hueTurn: CGFloat = 260

    init(ink: Ink) {
        self.ink = ink
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        alpha = 0.85
        dots.reserveCapacity(256)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Drawn at 2x at most: a moving, fading stroke looks the same, and a 3x store holds more than twice the pixels.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        contentScaleFactor = min(window?.screen.scale ?? 2, 2)
    }

    func style(_ theme: Theme) {
        switch ink {
        case .accent: colours = [theme.accent.sRGB]
        case .rainbow: colours = Self.rainbow(dark: theme.board.luminance < 0.4)
        }
        setNeedsDisplay()
    }

    func add(_ point: CGPoint) {
        let along = dots.last.map { $0.along + hypot(point.x - $0.at.x, point.y - $0.at.y) } ?? hueStart
        dots.append(Dot(at: point, time: CACurrentMediaTime(), along: along))
        if link == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    func clear() {
        dots.removeAll(keepingCapacity: true)
        hueStart += Self.hueTurn * 0.38
        stop()
        painted = .null
        setNeedsDisplay()
    }

    /// Moves anything besides the stroke on by a frame and returns the area it now covers.
    func step(_ now: CFTimeInterval) -> CGRect { .null }

    func drawExtras(_ c: CGContext, _ now: CFTimeInterval) {}

    @objc private func tick() {
        let now = CACurrentMediaTime()
        if let firstLive = dots.firstIndex(where: { now - $0.time <= Self.life }) {
            dots.removeFirst(firstLive)
        } else {
            dots.removeAll(keepingCapacity: true)
        }
        var area = step(now)
        for d in dots { area = area.union(CGRect(x: d.at.x - 6, y: d.at.y - 6, width: 12, height: 12)) }
        let dirty = area.union(painted)
        if !dirty.isNull { setNeedsDisplay(dirty) }
        painted = area
        if area.isNull { stop() }
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        let now = CACurrentMediaTime()
        if dots.count > 1 {
            c.setLineCap(.round)
            c.setLineJoin(.round)
            for i in 1..<dots.count {
                c.setStrokeColor(colours[Int(dots[i].along / Self.hueTurn * CGFloat(colours.count)) % colours.count])
                c.setLineWidth(2 + 7 * max(0, 1 - (now - dots[i].time) / Self.life))
                c.move(to: dots[i - 1].at)
                c.addLine(to: dots[i].at)
                c.strokePath()
            }
        }
        drawExtras(c, now)
    }

    /// Hand-picked stops around the wheel, deeper on light boards and lighter on dark ones, blended into a smooth band.
    private static func rainbow(dark: Bool) -> [CGColor] {
        let stops = (dark
            ? ["#ff6b6b", "#ffa94d", "#ffd43b", "#69db7c", "#3bc9db", "#748ffc", "#b197fc", "#f783ac"]
            : ["#f03e3e", "#fd7e14", "#f2a900", "#2fb344", "#0ca5c9", "#3b5bdb", "#8247e5", "#e64980"]).map { UIColor(hex: $0) }
        let steps = 9
        return stops.indices.flatMap { i in
            (0..<steps).map { k in stops[i].mixed(with: stops[(i + 1) % stops.count], by: CGFloat(k) / CGFloat(steps)).sRGB }
        }
    }
}

/// The stroke, plus small stars shed along the path that twinkle and fall away.
final class SparklyTrail: StrokeTrail {
    private struct Sparkle {
        var at: CGPoint, drift: CGVector, born: CFTimeInterval, life: CFTimeInterval
        var size: CGFloat, spin: CGFloat, phase: CGFloat, colour: Int
    }

    private var sparkles: [Sparkle] = []
    private var colours: [CGColor] = []
    private var last: CGPoint?
    private var owed: CGFloat = 0
    private static let most = 48, spacing: CGFloat = 9, fall: CGFloat = 150
    private static let star: CGPath = {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: -1))
        for k in 0..<4 {
            let a = CGFloat(k) * .pi / 2
            p.addQuadCurve(to: CGPoint(x: sin(a + .pi / 2), y: -cos(a + .pi / 2)), control: CGPoint(x: sin(a + .pi / 4) * 0.16, y: -cos(a + .pi / 4) * 0.16))
        }
        p.closeSubpath()
        return p
    }()

    override init(ink: Ink) {
        super.init(ink: ink)
        sparkles.reserveCapacity(Self.most)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func style(_ theme: Theme) {
        super.style(theme)
        colours = theme.board.luminance < 0.4
            ? [UIColor.white, UIColor(hex: "#ffe08a"), theme.accent.mixed(with: .white, by: 0.55)].map(\.sRGB)
            : [UIColor(hex: "#f2a900"), UIColor(hex: "#ff8a00"), UIColor(hex: "#f0508c")].map(\.sRGB)
    }

    override func add(_ point: CGPoint) {
        super.add(point)
        defer { last = point }
        guard let last, !UIAccessibility.isReduceMotionEnabled else { return }
        owed += hypot(point.x - last.x, point.y - last.y)
        let now = CACurrentMediaTime()
        while owed >= Self.spacing {
            owed -= Self.spacing
            shed(Sparkle(
                at: CGPoint(x: point.x + .random(in: -8...8), y: point.y + .random(in: -8...8)),
                drift: CGVector(dx: .random(in: -28...28), dy: .random(in: -46 ... -6)),
                born: now, life: .random(in: 0.55...0.9), size: .random(in: 3.5...7.5),
                spin: .random(in: -3...3), phase: .random(in: 0...(2 * .pi)), colour: .random(in: 0..<3)))
        }
    }

    private func shed(_ s: Sparkle) {
        if sparkles.count < Self.most { return sparkles.append(s) }
        if let oldest = sparkles.indices.min(by: { sparkles[$0].born < sparkles[$1].born }) { sparkles[oldest] = s }
    }

    override func clear() {
        sparkles.removeAll(keepingCapacity: true)
        last = nil
        owed = 0
        super.clear()
    }

    override func step(_ now: CFTimeInterval) -> CGRect {
        sparkles.removeAll { now - $0.born > $0.life }
        var area = CGRect.null
        for s in sparkles {
            let p = position(s, now)
            area = area.union(CGRect(x: p.x - s.size - 2, y: p.y - s.size - 2, width: 2 * s.size + 4, height: 2 * s.size + 4))
        }
        return area
    }

    override func drawExtras(_ c: CGContext, _ now: CFTimeInterval) {
        guard !colours.isEmpty else { return }
        for s in sparkles {
            let age = CGFloat(now - s.born), left = max(0, 1 - age / CGFloat(s.life))
            let p = position(s, now)
            c.saveGState()
            c.translateBy(x: p.x, y: p.y)
            c.rotate(by: s.spin * age)
            let r = s.size * left.squareRoot() * (0.75 + 0.25 * sin(s.phase + age * 28))
            c.scaleBy(x: r, y: r)
            c.setAlpha(min(1, left * 1.8))
            c.setFillColor(colours[s.colour])
            c.addPath(Self.star)
            c.fillPath()
            c.restoreGState()
        }
    }

    private func position(_ s: Sparkle, _ now: CFTimeInterval) -> CGPoint {
        let t = CGFloat(now - s.born)
        return CGPoint(x: s.at.x + s.drift.dx * t, y: s.at.y + s.drift.dy * t + Self.fall * t * t / 2)
    }
}

private extension UIColor {
    /// Plain sRGB: changing the stroke colour every segment then costs no colour conversion.
    var sRGB: CGColor {
        cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil) ?? cgColor
    }
}
