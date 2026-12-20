import BluntCore
import UIKit

final class OptionsPage: PanelPage {
    private static let accents = ["#2f4bff", "#7a5cff", "#ff4fd8", "#e5484d", "#ff8a1f", "#2f7a48", "#0f9ba8"]

    private let change: ((inout Settings) -> Void) -> Void
    private var settings: Settings
    private let preview = UIStackView()
    private lazy var previewHeight = preview.heightAnchor.constraint(equalToConstant: theme.keyHeight)
    private let keyHeightLabel = UILabel()
    private let hint = UILabel()
    private let stage = UIView()
    private var demo: Trail?
    private var demoPath: [CGPoint] = []
    private var demoLink: CADisplayLink?
    private var demoStart: CFTimeInterval = 0
    private var demoSent = 0

    init(settings: Settings, theme: Theme, change: @escaping ((inout Settings) -> Void) -> Void) {
        self.settings = settings
        self.change = change
        super.init(theme: theme)
        build()
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(_ settings: Settings) {
        let newTrail = settings.trail != self.settings.trail
        self.settings = settings
        if newTrail { playTrail() }
        keyHeightLabel.text = "\(Int(settings.keyHeight)) pt"
        hint.text = settings.autocorrect.hint
    }

    override func style(_ theme: Theme) {
        super.style(theme)
        drawPreview()
        demo?.style(theme)
    }

    private func set(_ f: @escaping (inout Settings) -> Void) { change(f) }

    private func build() {
        heading("Look")
        preview.spacing = 6
        preview.distribution = .fillEqually
        stack.addArrangedSubview(preview)
        stack.setCustomSpacing(10, after: preview)
        previewHeight.isActive = true
        drawPreview()

        keyHeightLabel.font = Theme.mono(12)
        styled { [keyHeightLabel] in keyHeightLabel.textColor = $0.muted }
        keyHeightLabel.text = "\(Int(settings.keyHeight)) pt"
        let slider = UISlider()
        slider.minimumValue = 36
        slider.maximumValue = 56
        slider.value = Float(settings.keyHeight)
        slider.accessibilityIdentifier = "option.keyHeight"
        slider.widthAnchor.constraint(equalToConstant: 170).isActive = true
        slider.addAction(UIAction { [weak self, weak slider] _ in
            guard let slider else { return }
            let v = Double(slider.value.rounded())
            if self?.settings.keyHeight != v { self?.set { $0.keyHeight = v } }
        }, for: .valueChanged)
        styled { slider.minimumTrackTintColor = $0.accent }

        let reset = button("Reset", id: "option.accent.reset") { [weak self] in self?.set { $0.accent = "" } }
        card([
            row("Colourway", colourways(), stacked: true),
            row("Accent", accents(reset), stacked: true),
            row("Key height", slider, detail: keyHeightLabel),
            row("Legends", segments("option.legend", Settings.Legend.allCases.map { ($0.rawValue.capitalized, $0) }, settings.legend) { [weak self] v in
                self?.set { $0.legend = v }
            }),
        ])

        heading("Keys")
        let language = settings.language
        card([
            row("Layout for \(language.name)", segments("option.layout", Layout.all.map { ($0.name, $0.id) }, settings.layout.id) { [weak self] v in
                self?.set { $0.layouts[language] = v }
            }, stacked: true),
            toggle("Number row", "numberRow", \.numberRow),
            toggle("Comma and full stop keys", "punctKeys", \.punctKeys),
            toggle("Key pop-ups", "popups", \.popups),
            toggle("Swipe typing", "swipe", \.swipe),
            row("Trail", trailChoice(), stacked: true),
        ])

        heading("Corrections")
        hint.numberOfLines = 0
        hint.font = Theme.ui(13)
        hint.text = settings.autocorrect.hint
        styled { [hint] in hint.textColor = $0.muted }
        let autocorrect = segments("option.autocorrect", Settings.Autocorrect.allCases.map { ($0.rawValue.capitalized, $0) }, settings.autocorrect) { [weak self] v in
            self?.set { $0.autocorrect = v }
        }
        let autocorrectRow = UIStackView(arrangedSubviews: [autocorrect, hint])
        autocorrectRow.axis = .vertical
        autocorrectRow.spacing = 8
        card([
            row("Autocorrect", autocorrectRow, stacked: true),
            toggle("Capital after a full stop", "autoCap", \.autoCap),
            toggle("Capitals for names (Paris, iPhone)", "properNouns", \.properNouns),
            toggle("Double space types a full stop", "doubleSpace", \.doubleSpace),
            toggle("Learn from what I type", "learn", \.learn),
        ])

        hint("English and French. Word data: wordfreq, SymSpell bigrams, the Cornell Movie-Dialogs Corpus, Tatoeba, Common Voice and Hunspell.")
            .font = Theme.ui(12)
    }

    private func toggle(_ title: String, _ id: String, _ key: WritableKeyPath<Settings, Bool>) -> UIView {
        let s = UISwitch()
        s.isOn = settings[keyPath: key]
        s.accessibilityIdentifier = "option.\(id)"
        s.addAction(UIAction { [weak self, weak s] _ in
            guard let s else { return }
            let on = s.isOn
            self?.set { $0[keyPath: key] = on }
        }, for: .valueChanged)
        styled { s.onTintColor = $0.accent }
        return row(title, s)
    }

    private func segments<V: Equatable>(_ id: String, _ items: [(String, V)], _ selected: V, _ pick: @escaping (V) -> Void) -> UISegmentedControl {
        let c = UISegmentedControl(items: items.map(\.0))
        c.selectedSegmentIndex = items.firstIndex { $0.1 == selected } ?? 0
        c.accessibilityIdentifier = id
        c.addAction(UIAction { [weak c] _ in
            guard let c else { return }
            pick(items[c.selectedSegmentIndex].1)
        }, for: .valueChanged)
        styled { t in
            c.backgroundColor = t.board.withAlphaComponent(0.6)
            c.selectedSegmentTintColor = t.board.luminance < 0.3 ? t.board.mixed(with: .white, by: 0.2) : .white
            c.setTitleTextAttributes([.foregroundColor: t.muted, .font: Theme.ui(13, .medium)], for: .normal)
            c.setTitleTextAttributes([.foregroundColor: t.ink, .font: Theme.ui(13, .semibold)], for: .selected)
        }
        return c
    }

    private func colourways() -> UIView {
        let row = UIStackView()
        row.spacing = 6
        row.distribution = .fillEqually
        for cw in Colourway.all {
            let b = Swatch(cw, dark: theme.userInterfaceStyle == .dark)
            b.accessibilityIdentifier = "option.colourway.\(cw.id)"
            b.addAction(UIAction { [weak self] _ in self?.set { $0.colourway = cw.id; $0.accent = "" } }, for: .touchUpInside)
            styled { [weak self] t in
                b.isSelected = self?.settings.colourway == cw.id
                b.layer.borderColor = b.isSelected ? t.accent.cgColor : t.line.cgColor
                b.layer.borderWidth = b.isSelected ? 2 : 1
            }
            row.addArrangedSubview(b)
        }
        return row
    }

    private func accents(_ reset: UIButton) -> UIView {
        let row = UIStackView()
        row.spacing = 10
        row.alignment = .center
        for hex in Self.accents {
            let dot = UIButton(type: .custom)
            dot.backgroundColor = UIColor(hex: hex)
            dot.layer.cornerRadius = 14
            dot.widthAnchor.constraint(equalToConstant: 28).isActive = true
            dot.heightAnchor.constraint(equalToConstant: 28).isActive = true
            dot.accessibilityIdentifier = "option.accent.\(hex.dropFirst())"
            dot.accessibilityLabel = "Accent \(hex)"
            dot.addAction(UIAction { [weak self] _ in self?.set { $0.accent = hex } }, for: .touchUpInside)
            styled { [weak self] t in
                let on = self?.settings.accent == hex
                dot.layer.borderWidth = on ? 3 : 0
                dot.layer.borderColor = t.key.cgColor
                dot.layer.shadowColor = UIColor(hex: hex).cgColor
                dot.layer.shadowOpacity = on ? 1 : 0
                dot.layer.shadowRadius = 0
                dot.layer.shadowOffset = .zero
                dot.layer.shadowPath = UIBezierPath(ovalIn: CGRect(x: -2, y: -2, width: 32, height: 32)).cgPath
            }
            row.addArrangedSubview(dot)
        }
        row.addArrangedSubview(UIView())
        row.addArrangedSubview(reset)
        return row
    }

    /// The choice, over a strip where each pick swipes once.
    private func trailChoice() -> UIView {
        let choice = segments("option.trail", Settings.Trail.allCases.map { ($0.rawValue.capitalized, $0) }, settings.trail) { [weak self] v in
            self?.set { $0.trail = v }
        }
        stage.heightAnchor.constraint(equalToConstant: 34).isActive = true
        let column = UIStackView(arrangedSubviews: [choice, stage])
        column.axis = .vertical
        column.spacing = 4
        return column
    }

    private func playTrail() {
        demoLink?.invalidate()
        demo?.removeFromSuperview()
        demo = settings.trail.makeView()
        guard let demo else { return }
        demo.frame = stage.bounds
        demo.style(theme)
        stage.addSubview(demo)
        let b = stage.bounds.insetBy(dx: 24, dy: 9)
        demoPath = (0...48).map { i in
            let t = CGFloat(i) / 48
            return CGPoint(x: b.minX + b.width * t, y: b.midY - sin(t * .pi * 3) * b.height / 2)
        }
        demoStart = CACurrentMediaTime()
        demoSent = 0
        let link = CADisplayLink(target: self, selector: #selector(demoTick))
        link.add(to: .main, forMode: .common)
        demoLink = link
    }

    @objc private func demoTick() {
        let due = min(demoPath.count, Int((CACurrentMediaTime() - demoStart) / 0.5 * Double(demoPath.count)) + 1)
        while demoSent < due {
            demo?.add(demoPath[demoSent])
            demoSent += 1
        }
        if demoSent == demoPath.count {
            demoLink?.invalidate()
            demoLink = nil
        }
    }

    /// A few keys in the current look, so colour, legend and height changes show while the keys are hidden.
    private func drawPreview() {
        preview.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let t = theme
        let specs: [KeySpec] = [
            KeySpec(action: .shift, width: 1, style: .modifier),
            KeySpec(action: .character("b"), width: 1, style: .letter),
            KeySpec(action: .character("l"), width: 1, style: .letter),
            KeySpec(action: .character("u"), width: 1, style: .letter),
            KeySpec(action: .character("n"), width: 1, style: .letter),
            KeySpec(action: .character("t"), width: 1, style: .letter),
            KeySpec(action: .return, width: 1, style: .action, label: "go"),
        ]
        for spec in specs {
            let k = KeyView(spec)
            k.isAccessibilityElement = false
            k.style(t, shift: .off, showsCapitals: false)
            preview.addArrangedSubview(k)
        }
        previewHeight.constant = t.keyHeight
    }

    private final class Swatch: UIControl {
        init(_ cw: Colourway, dark: Bool) {
            super.init(frame: .zero)
            let p = cw.palette
            let board = UIColor(hex: p?.board ?? (dark ? "#1d2025" : "#cfd3da"))
            let key = UIColor(hex: p?.key ?? (dark ? "#4b5059" : "#ffffff"))
            let mod = UIColor(hex: p?.mod ?? (dark ? "#2d3138" : "#a9afba"))
            let accent = UIColor(hex: p?.accent ?? (dark ? "#8c9dff" : "#2f4bff"))
            let ink = UIColor(hex: p?.ink ?? (dark ? "#ffffff" : "#14171c"))
            backgroundColor = board
            layer.cornerRadius = 9
            accessibilityLabel = cw.name
            accessibilityTraits = .button
            isAccessibilityElement = true
            let keys = UIStackView(arrangedSubviews: [mod, key, accent].map { c in
                let v = UIView()
                v.backgroundColor = c
                v.layer.cornerRadius = 3
                v.isUserInteractionEnabled = false
                return v
            })
            keys.spacing = 3
            keys.distribution = .fillEqually
            keys.isUserInteractionEnabled = false
            let name = UILabel()
            name.text = cw.name
            name.font = Theme.mono(10, .medium)
            name.textColor = ink
            name.textAlignment = .center
            name.adjustsFontSizeToFitWidth = true
            name.minimumScaleFactor = 0.7
            let column = UIStackView(arrangedSubviews: [keys, name])
            column.axis = .vertical
            column.spacing = 3
            column.isUserInteractionEnabled = false
            column.translatesAutoresizingMaskIntoConstraints = false
            addSubview(column)
            NSLayoutConstraint.activate([
                keys.heightAnchor.constraint(equalToConstant: 13),
                column.topAnchor.constraint(equalTo: topAnchor, constant: 6),
                column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
                column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
                column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            ])
        }

        required init?(coder: NSCoder) { fatalError() }
    }
}
