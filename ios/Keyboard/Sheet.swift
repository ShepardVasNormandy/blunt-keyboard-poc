import UIKit

/// A small choice laid over the keys. Any choice, Cancel or a tap outside closes it.
final class Sheet: UIView {
    struct Action {
        var title: String
        var id: String
        var destructive = false
        var run: () -> Void
    }

    private let closed: () -> Void

    init(title: String, actions: [Action], theme: Theme, closed: @escaping () -> Void) {
        self.closed = closed
        super.init(frame: .zero)
        backgroundColor = UIColor(white: 0.04, alpha: 0.45)
        accessibilityViewIsModal = true

        let card = UIStackView()
        card.axis = .vertical
        card.spacing = 8
        card.isLayoutMarginsRelativeArrangement = true
        card.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)
        card.backgroundColor = theme.board.mixed(with: theme.key, by: 0.7)
        card.layer.cornerRadius = 14
        card.translatesAutoresizingMaskIntoConstraints = false

        let heading = UILabel()
        heading.text = title
        heading.font = Theme.ui(16, .semibold)
        heading.textColor = theme.ink
        heading.numberOfLines = 2
        card.addArrangedSubview(heading)

        let danger = UIColor(hex: theme.isDark || theme.board.luminance < 0.3 ? "#ff8a80" : "#b3261e")
        for action in actions + [Action(title: "Cancel", id: "sheet.cancel") {}] {
            var config = UIButton.Configuration.plain()
            config.title = action.title
            config.baseForegroundColor = action.destructive ? danger : theme.ink
            config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
            config.background.backgroundColor = theme.key
            config.background.cornerRadius = 10
            config.background.strokeColor = theme.line
            config.background.strokeWidth = 1
            let button = UIButton(configuration: config)
            button.contentHorizontalAlignment = .leading
            button.accessibilityIdentifier = action.id
            button.addAction(UIAction { [weak self] _ in
                action.run()
                self?.close()
            }, for: .touchUpInside)
            card.addArrangedSubview(button)
        }
        addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            card.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tappedOutside(_:))))
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func tappedOutside(_ g: UITapGestureRecognizer) {
        if hitTest(g.location(in: self), with: nil) === self { close() }
    }

    private func close() {
        removeFromSuperview()
        closed()
    }
}
