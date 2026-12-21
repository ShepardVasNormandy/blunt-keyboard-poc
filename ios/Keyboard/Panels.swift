import BluntCore
import UIKit

/// Memory and Options, shown in place of the keys with tabs to move between them.
final class PanelView: UIView {
    enum Tab: String, CaseIterable { case keys = "Keys", memory = "Memory", options = "Options" }

    var onTab: (Tab) -> Void = { _ in }
    private let tabs = UIStackView()
    private let tabBox = UIView()
    private let body = UIView()
    private(set) var page: PanelPage?
    private var tab = Tab.options

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 24
        layer.cornerCurve = .continuous
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        tabs.distribution = .fillEqually
        tabs.spacing = 2
        tabs.translatesAutoresizingMaskIntoConstraints = false
        tabBox.layer.cornerRadius = 9
        tabBox.translatesAutoresizingMaskIntoConstraints = false
        tabBox.addSubview(tabs)
        for tab in Tab.allCases {
            let b = UIButton(type: .custom)
            b.setTitle(tab.rawValue, for: .normal)
            b.titleLabel?.font = Theme.ui(14, .medium)
            b.layer.cornerRadius = 7
            b.accessibilityIdentifier = "tab.\(tab.rawValue.lowercased())"
            b.addAction(UIAction { [weak self] _ in self?.onTab(tab) }, for: .touchUpInside)
            tabs.addArrangedSubview(b)
        }
        body.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tabBox)
        addSubview(body)
        NSLayoutConstraint.activate([
            tabBox.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            tabBox.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            tabBox.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            tabBox.heightAnchor.constraint(equalToConstant: 34),
            tabs.topAnchor.constraint(equalTo: tabBox.topAnchor, constant: 2),
            tabs.bottomAnchor.constraint(equalTo: tabBox.bottomAnchor, constant: -2),
            tabs.leadingAnchor.constraint(equalTo: tabBox.leadingAnchor, constant: 2),
            tabs.trailingAnchor.constraint(equalTo: tabBox.trailingAnchor, constant: -2),
            body.topAnchor.constraint(equalTo: tabBox.bottomAnchor, constant: 4),
            body.leadingAnchor.constraint(equalTo: leadingAnchor),
            body.trailingAnchor.constraint(equalTo: trailingAnchor),
            body.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ tab: Tab, page: PanelPage) {
        self.tab = tab
        self.page?.removeFromSuperview()
        self.page = page
        page.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(page)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: body.topAnchor),
            page.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            page.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: body.trailingAnchor),
        ])
    }

    func style(_ theme: Theme) {
        backgroundColor = theme.sheet.withAlphaComponent(0.86)
        overrideUserInterfaceStyle = theme.userInterfaceStyle
        tabBox.backgroundColor = theme.ink.withAlphaComponent(0.08)
        for (b, t) in zip(tabs.arrangedSubviews.compactMap { $0 as? UIButton }, Tab.allCases) {
            let on = t == tab
            b.backgroundColor = on ? theme.key : .clear
            b.setTitleColor(on ? theme.ink : theme.muted, for: .normal)
            b.accessibilityTraits = on ? [.button, .selected] : .button
            b.layer.shadowColor = theme.shadow.cgColor
            b.layer.shadowOpacity = on ? 1 : 0
            b.layer.shadowOffset = CGSize(width: 0, height: 1)
            b.layer.shadowRadius = 0
        }
        page?.style(theme)
    }
}

/// A scrolling page of headings, hints and cards of rows that recolour themselves when the theme changes.
class PanelPage: UIScrollView {
    let stack = UIStackView()
    private var stylers: [(Theme) -> Void] = []
    private(set) var theme: Theme

    init(theme: Theme) {
        self.theme = theme
        super.init(frame: .zero)
        alwaysBounceVertical = true
        contentInsetAdjustmentBehavior = .never
        if #available(iOS 26, *) {
            topEdgeEffect.isHidden = true
            bottomEdgeEffect.isHidden = true
        }
        stack.axis = .vertical
        stack.spacing = 6
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 20, trailing: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            stack.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func style(_ theme: Theme) {
        self.theme = theme
        indicatorStyle = theme.userInterfaceStyle == .dark ? .white : .black
        stylers.forEach { $0(theme) }
    }

    func styled(_ f: @escaping (Theme) -> Void) {
        stylers.append(f)
        f(theme)
    }

    func clear() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        stylers = []
    }

    // MARK: building blocks

    @discardableResult func heading(_ text: String) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = Theme.ui(17, .bold)
        l.accessibilityTraits = .header
        styled { l.textColor = $0.ink }
        if !stack.arrangedSubviews.isEmpty, let last = stack.arrangedSubviews.last { stack.setCustomSpacing(18, after: last) }
        stack.addArrangedSubview(l)
        return l
    }

    @discardableResult func hint(_ text: String, small: Bool = false) -> UILabel {
        let l = UILabel()
        l.text = text
        l.numberOfLines = 0
        l.font = small ? Theme.ui(12, .medium) : Theme.ui(13.5)
        styled { l.textColor = $0.muted }
        stack.addArrangedSubview(l)
        return l
    }

    func card(_ rows: [UIView]) {
        let card = UIStackView(arrangedSubviews: [])
        card.axis = .vertical
        card.layer.cornerRadius = 10
        card.clipsToBounds = true
        for (i, row) in rows.enumerated() {
            if i > 0 {
                let line = UIView()
                line.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale).isActive = true
                styled { line.backgroundColor = $0.line }
                card.addArrangedSubview(line)
            }
            card.addArrangedSubview(row)
        }
        styled { card.backgroundColor = $0.key }
        stack.addArrangedSubview(card)
    }

    /// A label on the left and something on the right, or under it when `stacked`.
    func row(_ text: String, _ accessory: UIView? = nil, detail: UILabel? = nil, stacked: Bool = false) -> UIView {
        let label = UILabel()
        label.text = text
        label.numberOfLines = 0
        label.font = Theme.ui(15, .medium)
        styled { label.textColor = $0.ink }
        let left = UIStackView(arrangedSubviews: [label] + (detail.map { [$0] } ?? []))
        left.axis = .vertical
        left.spacing = 2
        let row = UIStackView(arrangedSubviews: [left] + (accessory.map { [$0] } ?? []))
        row.axis = stacked ? .vertical : .horizontal
        row.alignment = stacked ? .fill : .center
        row.spacing = stacked ? 8 : 12
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12)
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 46).isActive = true
        accessory?.setContentHuggingPriority(.required, for: .horizontal)
        accessory?.setContentCompressionResistancePriority(.required, for: .horizontal)
        return row
    }

    func segments<V: Equatable>(_ id: String, _ items: [(String, V)], _ selected: V, _ pick: @escaping (V) -> Void) -> UISegmentedControl {
        let c = UISegmentedControl(items: items.map(\.0))
        c.selectedSegmentIndex = items.firstIndex { $0.1 == selected } ?? 0
        c.accessibilityIdentifier = id
        c.addAction(UIAction { [weak c] _ in
            guard let c else { return }
            pick(items[c.selectedSegmentIndex].1)
        }, for: .valueChanged)
        styled { t in
            c.backgroundColor = t.ink.withAlphaComponent(0.07)
            c.selectedSegmentTintColor = t.isDark ? UIColor(white: 1, alpha: 0.22) : .white
            c.setTitleTextAttributes([.foregroundColor: t.muted, .font: Theme.ui(13, .medium)], for: .normal)
            c.setTitleTextAttributes([.foregroundColor: t.ink, .font: Theme.ui(13, .semibold)], for: .selected)
        }
        return c
    }

    func button(_ title: String, id: String, danger: Bool = false, run: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .system)
        b.accessibilityIdentifier = id
        b.addAction(UIAction { _ in run() }, for: .touchUpInside)
        styled { t in
            var c = UIButton.Configuration.plain()
            c.title = title
            c.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 11, bottom: 5, trailing: 11)
            c.baseForegroundColor = danger ? UIColor(hex: t.userInterfaceStyle == .dark ? "#ff8a80" : "#b3261e") : t.ink
            c.background.strokeColor = t.ink.withAlphaComponent(0.22)
            c.background.strokeWidth = 1
            c.background.cornerRadius = 8
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
                var a = $0
                a.font = Theme.ui(14, .medium)
                return a
            }
            b.configuration = c
        }
        return b
    }
}
