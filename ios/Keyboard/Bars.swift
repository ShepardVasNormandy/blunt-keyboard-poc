import BluntCore
import UIKit

/// The line above the suggestions that says what the keyboard just did.
final class StatusLine: UIView {
    let text = UILabel()
    let undo = UIButton(type: .system)
    let menu = UIButton(type: .system)
    static let height: CGFloat = 26

    override init(frame: CGRect) {
        super.init(frame: frame)
        text.font = Theme.mono(11.5)
        text.lineBreakMode = .byTruncatingHead
        text.accessibilityIdentifier = "status.text"
        for (button, title, id) in [(undo, "Undo", "status.undo"), (menu, "Options", "status.options")] {
            var config = UIButton.Configuration.plain()
            config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8)
            config.attributedTitle = AttributedString(title, attributes: AttributeContainer([
                .font: Theme.mono(12, .medium), .underlineStyle: NSUnderlineStyle.single.rawValue,
            ]))
            button.configuration = config
            button.accessibilityIdentifier = id
        }
        menu.accessibilityLabel = "Options and memory"
        let stack = UIStackView(arrangedSubviews: [text, undo, menu])
        stack.alignment = .center
        stack.spacing = 0
        text.setContentHuggingPriority(.defaultLow, for: .horizontal)
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ status: String, canUndo: Bool, theme: Theme) {
        text.text = status
        text.textColor = theme.ink.withAlphaComponent(0.78)
        undo.isHidden = !canUndo
        undo.tintColor = theme.ink
        menu.tintColor = theme.ink
    }
}

/// Three suggestions, the one space would take in the middle.
final class SuggestionBar: UIView {
    var onPick: (Int) -> Void = { _ in }
    var onHold: (Int) -> Void = { _ in }

    private let slots = (0..<3).map { _ in Slot() }
    private let dividers = (0..<2).map { _ in UIView() }
    static let height: CGFloat = 42

    override init(frame: CGRect) {
        super.init(frame: frame)
        for (i, slot) in slots.enumerated() {
            slot.accessibilityIdentifier = "suggestion.\(i)"
            slot.addAction(UIAction { [weak self] _ in self?.onPick(i) }, for: .touchUpInside)
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.minimumPressDuration = 0.52
            slot.addGestureRecognizer(hold)
            addSubview(slot)
        }
        dividers.forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let slot = g.view as? Slot, let i = slots.firstIndex(of: slot) else { return }
        onHold(i)
    }

    func show(_ items: [ViewState.Slot?], theme: Theme) {
        for (slot, item) in zip(slots, items) { slot.show(item, theme: theme) }
        for (i, d) in dividers.enumerated() {
            d.backgroundColor = theme.ink.withAlphaComponent(0.18)
            d.isHidden = items[i]?.isPrimary == true || items[i + 1]?.isPrimary == true
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = (bounds.width - 8) / 3
        for (i, slot) in slots.enumerated() {
            slot.frame = CGRect(x: 4 + CGFloat(i) * w, y: 4, width: w, height: bounds.height - 6)
        }
        for (i, d) in dividers.enumerated() {
            d.frame = CGRect(x: 4 + CGFloat(i + 1) * w - 0.5, y: bounds.height * 0.3, width: 1, height: bounds.height * 0.44)
        }
    }

    private final class Slot: UIControl {
        let label = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            label.textAlignment = .center
            label.lineBreakMode = .byTruncatingMiddle
            label.isUserInteractionEnabled = false
            addSubview(label)
            layer.cornerRadius = 7
            layer.shadowOffset = CGSize(width: 0, height: 1)
            layer.shadowRadius = 0
            isAccessibilityElement = true
            accessibilityTraits = .button
        }

        required init?(coder: NSCoder) { fatalError() }

        func show(_ item: ViewState.Slot?, theme: Theme) {
            label.text = item?.label
            accessibilityLabel = item?.label
            isEnabled = item != nil && item?.isGhost != true
            let ghost = item?.isGhost == true
            label.font = ghost ? UIFont.italicSystemFont(ofSize: 17) : theme.font(17)
            label.textColor = theme.ink.withAlphaComponent(ghost ? 0.55 : 1)
            let primary = item?.isPrimary == true
            backgroundColor = primary ? theme.key : .clear
            layer.shadowOpacity = primary ? 1 : 0
            layer.shadowColor = theme.shadow.cgColor
        }

        override var isHighlighted: Bool {
            didSet { alpha = isHighlighted ? 0.55 : 1 }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            label.frame = bounds.insetBy(dx: 6, dy: 0)
            layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 7).cgPath
        }
    }
}
