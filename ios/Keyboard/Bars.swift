import BluntCore
import UIKit

/// The row above the keys: Options, then three suggestions with the one space would take in the middle.
/// A message about what the keyboard just did takes the suggestions' place for a moment, with Undo when that can be undone.
final class SuggestionBar: UIView {
    var onPick: (Int) -> Void = { _ in }
    var onHold: (Int) -> Void = { _ in }
    let options = UIButton(type: .system)
    let undo = UIButton(type: .system)

    private let slots = (0..<3).map { _ in Slot() }
    private let dividers = (0..<2).map { _ in UIView() }
    private let message = UILabel()
    private static let optionsWidth: CGFloat = 44

    static func height(compact: Bool) -> CGFloat { compact ? 34 : 42 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        options.setImage(UIImage(systemName: "gearshape", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17)), for: .normal)
        options.accessibilityIdentifier = "bar.options"
        options.accessibilityLabel = "Options and memory"
        addSubview(options)
        for (i, slot) in slots.enumerated() {
            slot.accessibilityIdentifier = "suggestion.\(i)"
            slot.addAction(UIAction { [weak self] _ in self?.onPick(i) }, for: .touchUpInside)
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.minimumPressDuration = 0.52
            slot.addGestureRecognizer(hold)
            addSubview(slot)
        }
        dividers.forEach(addSubview)
        message.numberOfLines = 2
        message.adjustsFontSizeToFitWidth = true
        message.minimumScaleFactor = 0.85
        message.font = Theme.ui(14)
        message.accessibilityIdentifier = "bar.message"
        addSubview(message)
        var config = UIButton.Configuration.plain()
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14)
        config.background.cornerRadius = 8.5
        undo.configuration = config
        undo.accessibilityIdentifier = "bar.undo"
        addSubview(undo)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let slot = g.view as? Slot, let i = slots.firstIndex(of: slot) else { return }
        onHold(i)
    }

    /// `note`, when set, shows in place of the suggestions.
    func show(_ items: [ViewState.Slot?], note: String?, canUndo: Bool, theme: Theme) {
        let noting = note != nil
        options.tintColor = theme.muted
        for (i, (slot, item)) in zip(slots, items).enumerated() {
            slot.show(item, middle: i == 1, theme: theme)
            slot.isHidden = noting
        }
        for (i, d) in dividers.enumerated() {
            d.backgroundColor = theme.ink.withAlphaComponent(0.16)
            d.isHidden = noting || items[i]?.isPrimary == true || items[i + 1]?.isPrimary == true
        }
        message.text = note
        message.textColor = theme.ink.withAlphaComponent(0.78)
        message.isHidden = !noting
        undo.isHidden = !(noting && canUndo)
        var config = undo.configuration
        config?.attributedTitle = AttributedString("Undo", attributes: AttributeContainer([.font: Theme.ui(15, .semibold)]))
        config?.baseForegroundColor = theme.ink
        config?.background.backgroundColor = theme.key
        undo.configuration = config
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height, left = Self.optionsWidth
        options.frame = CGRect(x: 0, y: 0, width: left, height: h)
        // The middle slot sits over the middle of the keys, like the space bar.
        let middle = (w - 2 * left) / 3
        let edges = [left, (w - middle) / 2, (w + middle) / 2, w - 4]
        for (i, slot) in slots.enumerated() {
            slot.frame = CGRect(x: edges[i], y: 4, width: edges[i + 1] - edges[i], height: h - 8).insetBy(dx: 2, dy: 0)
        }
        for (i, d) in dividers.enumerated() {
            d.frame = CGRect(x: edges[i + 1] - 0.5, y: h * 0.3, width: 1, height: h * 0.4)
        }
        let undoSize = undo.isHidden ? .zero : undo.sizeThatFits(CGSize(width: 120, height: h))
        undo.frame = CGRect(x: w - 8 - undoSize.width, y: (h - undoSize.height) / 2, width: undoSize.width, height: undoSize.height)
        message.frame = CGRect(x: left + 4, y: 0, width: (undo.isHidden ? w - 8 : undo.frame.minX - 10) - left - 4, height: h)
    }

    private final class Slot: UIControl {
        let label = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            label.textAlignment = .center
            label.lineBreakMode = .byTruncatingMiddle
            label.isUserInteractionEnabled = false
            addSubview(label)
            layer.cornerRadius = 8.5
            layer.cornerCurve = .continuous
            isAccessibilityElement = true
            accessibilityTraits = .button
        }

        required init?(coder: NSCoder) { fatalError() }

        func show(_ item: ViewState.Slot?, middle: Bool, theme: Theme) {
            label.text = item?.label
            accessibilityLabel = item?.label
            let ghost = item?.isGhost == true, primary = item?.isPrimary == true
            isEnabled = item != nil && !ghost
            label.font = ghost ? .italicSystemFont(ofSize: 17) : Theme.ui(17, middle ? .semibold : .regular)
            label.textColor = theme.ink.withAlphaComponent(ghost ? 0.55 : 1)
            backgroundColor = primary ? theme.key : .clear
            accessibilityTraits = primary ? [.button, .selected] : .button
        }

        override var isHighlighted: Bool {
            didSet { alpha = isHighlighted ? 0.55 : 1 }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            label.frame = bounds.insetBy(dx: 6, dy: 0)
        }
    }
}
