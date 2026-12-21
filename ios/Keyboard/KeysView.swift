import BluntCore
import UIKit

/// Draws a KeyPlan and turns touches into taps, holds and swipes. It knows nothing about words.
final class KeysView: UIView {
    struct Options: Equatable {
        var swipe = true, popups = true
        var trail = Settings.Trail.plain
    }

    var onEvent: (TypingSession.Event) -> Void = { _ in }
    var haptics: Haptics?
    var onLanguage: () -> Void = {}
    var onGlobe: (UIView, UIEvent?) -> Void = { _, _ in }
    /// Letter centres in key widths, after every layout.
    var onCentres: ([Character: Point]) -> Void = { _ in }

    private(set) var plan: KeyPlan?
    private var theme: Theme?
    private var options = Options()
    private var shift = ViewState.Shift.off

    private var keys: [KeyView] = []
    private var hits: [CGRect] = []
    private var pitch: CGFloat = 36
    private var laidOut = CGSize.zero

    private var trail: Trail?
    private var trailStyle = Settings.Trail.off
    private let balloon = UILabel()
    private let variants = UIStackView()

    static let side: CGFloat = 6.5, top: CGFloat = 6, bottom: CGFloat = 2, gap: CGFloat = 6
    private static let holdTime = 0.38, swipeStart: CGFloat = 0.45, swipeMin: CGFloat = 0.8

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        clipsToBounds = false
        balloon.textAlignment = .center
        balloon.layer.cornerRadius = 9
        balloon.layer.masksToBounds = false
        balloon.layer.shadowOffset = CGSize(width: 0, height: 2)
        balloon.layer.shadowRadius = 5
        balloon.layer.shadowOpacity = 1
        balloon.isHidden = true
        addSubview(balloon)
        variants.axis = .horizontal
        variants.distribution = .fillEqually
        variants.layoutMargins = UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
        variants.isLayoutMarginsRelativeArrangement = true
        variants.layer.cornerRadius = 9
        variants.layer.shadowOffset = CGSize(width: 0, height: 2)
        variants.layer.shadowRadius = 5
        variants.layer.shadowOpacity = 1
        variants.isHidden = true
        addSubview(variants)
    }

    required init?(coder: NSCoder) { fatalError() }

    static func rowGap(_ keyHeight: CGFloat) -> CGFloat { keyHeight > 40 ? 11 : 6 }

    static func height(rows: Int, keyHeight h: CGFloat) -> CGFloat {
        top + bottom + CGFloat(rows) * h + CGFloat(rows - 1) * rowGap(h)
    }

    func show(_ plan: KeyPlan, theme: Theme, shift: ViewState.Shift, options: Options) {
        self.options = options
        if options.trail != trailStyle { swapTrail(options.trail) }
        let rebuild = plan != self.plan
        guard rebuild || theme != self.theme || shift != self.shift else { return }
        if rebuild || theme.keyHeight != self.theme?.keyHeight {
            laidOut = .zero
            setNeedsLayout()
        }
        self.theme = theme
        self.shift = shift
        if rebuild {
            dropAll()
            keys.forEach { $0.removeFromSuperview() }
            self.plan = plan
            keys = plan.rows.flatMap { $0 }.compactMap { if case .key(let spec) = $0 { KeyView(spec) } else { nil } }
            keys.forEach { insertSubview($0, at: 0) }
        }
        let capitals = shift != .off && plan.context.layer == .letters
        keys.forEach { $0.style(theme, shift: shift, showsCapitals: capitals) }
        trail?.style(theme)
        balloon.backgroundColor = theme.key
        balloon.textColor = theme.ink
        balloon.layer.shadowColor = theme.shadow.cgColor
        variants.backgroundColor = theme.key
        variants.layer.shadowColor = theme.shadow.cgColor
    }

    // MARK: layout

    override func layoutSubviews() {
        super.layoutSubviews()
        trail?.frame = bounds
        guard let plan, let theme, bounds.size != laidOut, bounds.width > 0 else { return }
        laidOut = bounds.size
        let h = theme.keyHeight, rowGap = Self.rowGap(h), g = Self.gap
        let unit = (bounds.width - 2 * Self.side - 9 * g) / 10
        pitch = unit + g
        hits = []
        var index = 0
        var rowTop = Self.top
        for (r, row) in plan.rows.enumerated() {
            let specs = row.compactMap { if case .key(let s) = $0 { s } else { nil } }
            let fixed = specs.reduce(0) { $0 + ($1.width ?? 0) * unit } + CGFloat(specs.count - 1) * g
            let left = max(0, bounds.width - 2 * Self.side - fixed)
            let flexKeys = specs.filter { $0.width == nil }.count
            let springs = row.filter { $0 == .spring }.count
            let springWidth = flexKeys == 0 && springs > 0 ? left / CGFloat(springs) : 0
            let flexWidth = flexKeys > 0 ? left / CGFloat(flexKeys) : 0
            var x = Self.side
            var frames: [CGRect] = []
            for item in row {
                switch item {
                case .spring: x += springWidth
                case .key(let spec):
                    let w = spec.width.map { $0 * unit } ?? flexWidth
                    frames.append(CGRect(x: x, y: rowTop, width: w, height: h))
                    x += w + g
                }
            }
            let bandTop = r == 0 ? 0 : rowTop - rowGap / 2
            let bandBottom = r == plan.rows.count - 1 ? bounds.height : rowTop + h + rowGap / 2
            for (i, f) in frames.enumerated() {
                let l = i == 0 ? 0 : (frames[i - 1].maxX + f.minX) / 2
                let rr = i == frames.count - 1 ? bounds.width : (f.maxX + frames[i + 1].minX) / 2
                hits.append(CGRect(x: l, y: bandTop, width: rr - l, height: bandBottom - bandTop))
                keys[index].frame = f
                index += 1
            }
            rowTop += h + rowGap
        }
        if plan.context.layer == .letters {
            var centres: [Character: Point] = [:]
            for key in keys {
                if case .character(let ch) = key.spec.action, ch.isLetter {
                    centres[ch] = Point(Double(key.center.x / pitch), Double(key.center.y / pitch))
                }
            }
            onCentres(centres)
        }
    }

    private func keyIndex(at p: CGPoint) -> Int? {
        if let i = hits.firstIndex(where: { $0.contains(p) }) { return i }
        return hits.indices.min { distance(hits[$0], p) < distance(hits[$1], p) }
    }

    private func distance(_ r: CGRect, _ p: CGPoint) -> CGFloat {
        hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
    }

    // MARK: touches

    @MainActor private final class Press {
        enum Mode { case tap, swipe, repeating, hold, caret, globe, done }
        var key: Int
        var mode = Mode.tap
        let start: CGPoint
        var at: CGPoint
        var points: [CGPoint]
        var repeats = 0
        var timer: Timer?
        var lastProgress: CFTimeInterval = 0
        var hoverKey: Int?
        var caretX: CGFloat = 0
        var choices: [Character] = []
        var choice: Character?
        var choicesLeft: CGFloat = 0, cell: CGFloat = 0
        init(key: Int, at p: CGPoint) { self.key = key; start = p; at = p; points = [p] }
    }

    private var presses: [ObjectIdentifier: Press] = [:]

    private func spec(_ press: Press) -> KeySpec { keys[press.key].spec }

    private func shown(_ ch: Character) -> Character {
        guard shift != .off, plan?.context.layer == .letters else { return ch }
        let up = String(ch).uppercased()
        return up.count == 1 ? Character(up) : ch
    }

    private var canSwipe: Bool { options.swipe && plan?.context.layer == .letters }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let p = touch.location(in: self)
            guard let index = keyIndex(at: p) else { continue }
            if presses.values.contains(where: { $0.mode == .swipe }) { continue }
            // A second finger finishes the first one's key: fast two-thumb typing overlaps.
            for other in presses.values where other.mode == .tap { tap(other) }
            let press = Press(key: index, at: p)
            presses[ObjectIdentifier(touch)] = press
            keys[index].isDown = true
            haptics?.play(keys[index].spec.action.feel)
            switch keys[index].spec.action {
            case .character(let ch):
                showBalloon(index)
                if Layout.variants[ch] != nil {
                    press.timer = after(Self.holdTime) { [weak self, weak press] in
                        if let self, let press { self.openVariants(press) }
                    }
                }
            case .delete:
                onEvent(.backspace)
                press.mode = .repeating
                press.timer = after(Self.holdTime) { [weak self, weak press] in
                    if let self, let press { self.repeatDelete(press) }
                }
            case .shift:
                press.mode = .done
                onEvent(.shift)
            case .layer(let layer):
                press.mode = .done
                onEvent(.layer(layer))
            case .globe:
                press.mode = .globe
                onGlobe(self, event)
            case .space, .return, .language:
                break
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let press = presses[ObjectIdentifier(touch)] else { continue }
            let p = touch.location(in: self)
            press.at = p
            let spec = spec(press)
            if press.mode == .tap {
                if spec.action == .space {
                    if abs(p.x - press.start.x) > 14 {
                        press.mode = .caret
                        press.caretX = p.x
                    }
                } else if case .character(let ch) = spec.action {
                    if canSwipe, ch.isASCII, ch.isLetter {
                        if hypot(p.x - press.start.x, p.y - press.start.y) > pitch * Self.swipeStart { beginSwipe(press) }
                    } else if let now = keyIndex(at: p), now != press.key, case .character = keys[now].spec.action {
                        press.timer?.invalidate()
                        keys[press.key].isDown = false
                        press.key = now
                        keys[now].isDown = true
                        showBalloon(now)
                    }
                }
            }
            switch press.mode {
            case .swipe:
                for c in event?.coalescedTouches(for: touch) ?? [touch] {
                    let q = c.location(in: self)
                    guard let last = press.points.last, hypot(q.x - last.x, q.y - last.y) >= 1.5 else { continue }
                    press.points.append(q)
                    trail?.add(q)
                }
                if let now = keyIndex(at: p), now != press.hoverKey, case .character = keys[now].spec.action {
                    press.hoverKey = now
                    haptics?.play(.hover)
                }
                let now = CACurrentMediaTime()
                if now - press.lastProgress > 0.11, press.points.count > 6 {
                    press.lastProgress = now
                    onEvent(.swipeProgress(normalised(press.points)))
                }
            case .caret:
                let steps = Int((p.x - press.caretX) / 9)
                if steps != 0 {
                    press.caretX += CGFloat(steps) * 9
                    onEvent(.moveCaret(steps))
                }
            case .hold: pickVariant(press, at: p.x)
            case .globe: onGlobe(self, event)
            case .tap, .repeating, .done: break
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let press = presses.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            press.timer?.invalidate()
            keys[press.key].isDown = false
            switch press.mode {
            case .tap: tap(press)
            case .swipe:
                var length: CGFloat = 0
                for i in press.points.indices.dropFirst() {
                    length += hypot(press.points[i].x - press.points[i - 1].x, press.points[i].y - press.points[i - 1].y)
                }
                if length < pitch * Self.swipeMin { tap(press) } else { onEvent(.swipe(normalised(press.points))) }
            case .hold:
                variants.isHidden = true
                if let ch = press.choice { onEvent(.character(ch)) }
            case .globe: onGlobe(self, event)
            case .repeating, .caret, .done: break
            }
            if presses.isEmpty { balloon.isHidden = true }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if let press = presses.removeValue(forKey: ObjectIdentifier(touch)) { drop(press) }
        }
    }

    private func dropAll() {
        presses.values.forEach(drop)
        presses = [:]
    }

    private func drop(_ press: Press) {
        press.timer?.invalidate()
        if keys.indices.contains(press.key) { keys[press.key].isDown = false }
        balloon.isHidden = true
        variants.isHidden = true
    }

    private func tap(_ press: Press) {
        press.mode = .done
        press.timer?.invalidate()
        keys[press.key].isDown = false
        balloon.isHidden = true
        switch spec(press).action {
        case .character(let ch): onEvent(.character(shown(ch)))
        case .space: onEvent(.space)
        case .return: onEvent(.return)
        case .language: onLanguage()
        default: break
        }
    }

    private func repeatDelete(_ press: Press) {
        press.repeats += 1
        onEvent(press.repeats > 14 ? .backspaceWord : .backspace)
        press.timer = after(press.repeats > 14 ? 0.19 : 0.075) { [weak self, weak press] in
            if let self, let press { self.repeatDelete(press) }
        }
    }

    private func beginSwipe(_ press: Press) {
        press.mode = .swipe
        press.timer?.invalidate()
        press.hoverKey = press.key
        keys[press.key].isDown = false
        balloon.isHidden = true
        trail?.clear()
        if let trail { press.points.forEach(trail.add) }
    }

    private func swapTrail(_ style: Settings.Trail) {
        trail?.removeFromSuperview()
        trailStyle = style
        trail = style.makeView()
        guard let trail else { return }
        trail.frame = bounds
        if let theme { trail.style(theme) }
        insertSubview(trail, belowSubview: balloon)
    }

    private func normalised(_ points: [CGPoint]) -> [Point] {
        points.map { Point(Double($0.x / pitch), Double($0.y / pitch)) }
    }

    private func after(_ seconds: TimeInterval, _ run: @escaping @MainActor @Sendable () -> Void) -> Timer {
        Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated { run() } }
    }

    // MARK: pop-ups

    private func showBalloon(_ index: Int) {
        guard options.popups, let theme, case .character(let ch) = keys[index].spec.action else { return }
        let f = keys[index].frame
        let w = max(f.width, 30) * 1.4
        balloon.text = String(shown(ch))
        balloon.font = Theme.ui(theme.keyHeight * 0.72)
        balloon.frame = CGRect(x: min(max(f.midX - w / 2, 2), bounds.width - w - 2), y: f.minY - f.height * 1.25, width: w, height: f.height * 1.2)
        balloon.layer.shadowPath = UIBezierPath(roundedRect: balloon.bounds, cornerRadius: 9).cgPath
        balloon.isHidden = false
        bringSubviewToFront(balloon)
    }

    private func openVariants(_ press: Press) {
        guard let theme, case .character(let ch) = spec(press).action, let list = Layout.variants[ch] else { return }
        press.mode = .hold
        balloon.isHidden = true
        press.choices = list.map(shown)
        let f = keys[press.key].frame
        let cell = max(f.width, 32)
        let w = cell * CGFloat(list.count) + 8
        let left = min(max(f.midX - cell / 2 - 4, 2), bounds.width - w - 2)
        variants.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for c in press.choices {
            let l = UILabel()
            l.text = String(c)
            l.textAlignment = .center
            l.font = Theme.ui(theme.keyHeight * 0.5)
            l.layer.cornerRadius = 6
            l.layer.masksToBounds = true
            l.isAccessibilityElement = true
            l.accessibilityIdentifier = "variant.\(c)"
            variants.addArrangedSubview(l)
        }
        variants.frame = CGRect(x: left, y: f.minY - f.height * 1.25, width: w, height: f.height * 1.15)
        variants.layer.shadowPath = UIBezierPath(roundedRect: variants.bounds, cornerRadius: 9).cgPath
        variants.isHidden = false
        bringSubviewToFront(variants)
        press.choicesLeft = left + 4
        press.cell = cell
        pickVariant(press, at: press.at.x)
    }

    private func pickVariant(_ press: Press, at x: CGFloat) {
        guard let theme, !press.choices.isEmpty else { return }
        let i = min(press.choices.count - 1, max(0, Int(((x - press.choicesLeft) / press.cell).rounded(.down))))
        press.choice = press.choices[i]
        for (k, view) in variants.arrangedSubviews.enumerated() {
            guard let l = view as? UILabel else { continue }
            l.backgroundColor = k == i ? theme.accent : .clear
            l.textColor = k == i ? theme.accentInk : theme.ink
        }
    }
}
