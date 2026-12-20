import BluntCore
import UIKit

final class KeyView: UIView {
    let spec: KeySpec
    private let label = UILabel()
    private let icon = UIImageView()

    var isDown = false { didSet { if isDown != oldValue { restyle() } } }
    private var theme: Theme?
    private var shift = ViewState.Shift.off

    init(_ spec: KeySpec) {
        self.spec = spec
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityIdentifier = spec.id
        accessibilityTraits = spec.style == .letter ? .keyboardKey : [.keyboardKey, .button]
        layer.cornerRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowRadius = 0
        layer.shadowOpacity = 1
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        icon.contentMode = .center
        addSubview(label)
        addSubview(icon)
    }

    required init?(coder: NSCoder) { fatalError() }

    func style(_ theme: Theme, shift: ViewState.Shift, showsCapitals: Bool) {
        self.theme = theme
        self.shift = shift
        if case .character(let ch) = spec.action {
            let shown = showsCapitals ? String(ch).uppercased() : String(ch)
            label.text = shown
            accessibilityLabel = shown
        }
        restyle()
    }

    private func restyle() {
        guard let t = theme else { return }
        let h = t.keyHeight
        var background = t.key, ink = t.ink
        var symbol: String?
        switch spec.action {
        case .character(let ch):
            label.font = Theme.ui(ch.isLetter ? h * 0.5 : h * 0.44, .regular)
        case .space:
            label.text = spec.label
            label.font = Theme.ui(min(15, h * 0.36), .regular)
            ink = t.muted
            accessibilityLabel = "space"
        case .return:
            label.text = spec.label
            label.font = Theme.ui(min(16, h * 0.38), .medium)
            accessibilityLabel = spec.label
        case .layer:
            label.text = spec.label
            label.font = Theme.ui(min(16, h * 0.38), .medium)
            accessibilityLabel = spec.label
        case .language:
            label.text = spec.label
            label.font = Theme.ui(min(15, h * 0.36), .semibold)
            accessibilityLabel = spec.label
            accessibilityHint = "Switches language"
        case .shift:
            symbol = shift == .lock ? "capslock.fill" : shift == .once ? "shift.fill" : "shift"
            accessibilityLabel = "Shift"
            accessibilityValue = shift == .lock ? "Caps lock" : shift == .once ? "On" : "Off"
        case .delete:
            symbol = isDown ? "delete.left.fill" : "delete.left"
            accessibilityLabel = "Delete"
        case .globe:
            symbol = "globe"
            accessibilityLabel = "Next keyboard"
        }
        switch spec.style {
        case .letter, .space: break
        case .modifier:
            let lit = spec.action == .shift && shift != .off
            background = lit ? t.key : t.mod
            ink = lit ? (shift == .lock ? t.accent : t.ink) : t.modInk
        case .action:
            background = t.accent
            ink = t.accentInk
        }
        if isDown { background = spec.style == .modifier ? t.key : t.pressedKey }
        if isDown, spec.style == .modifier { ink = t.ink }
        backgroundColor = background
        label.textColor = ink
        icon.tintColor = ink
        icon.image = symbol.flatMap {
            UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: min(20, h * 0.46), weight: .regular))
        }
        layer.shadowColor = t.shadow.cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 2, dy: 0).offsetBy(dx: 0, dy: spec.style == .letter ? -1 : 0)
        icon.frame = bounds
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
    }
}
