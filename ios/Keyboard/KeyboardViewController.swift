import BluntCore
import UIKit
import os

final class KeyboardViewController: UIInputViewController {
    private let made = CACurrentMediaTime()
    private let log = Logger(subsystem: "blunt.keyboard", category: "timing")

    private var session: TypingSession!
    private let bar = SuggestionBar()
    private let keys = KeysView()
    private var panel: PanelView?
    private lazy var height = view.heightAnchor.constraint(equalToConstant: 290)
    private lazy var barHeight = bar.heightAnchor.constraint(equalToConstant: SuggestionBar.height(compact: false))
    private let taptic = Taptic()
    #if DEBUG
    private lazy var haptics: Haptics = HapticsProbe(taptic, in: view)
    #else
    private lazy var haptics: Haptics = taptic
    #endif
    private var saveTimer: Timer?, recheckTimer: Timer?, noteTimer: Timer?
    /// The session's last message, while it shows in the suggestion row.
    private var note: String?
    private var said = ""
    /// Which memory the Memory panel shows in en+fr.
    private var memoryLanguage = Language.en

    override func viewDidLoad() {
        super.viewDidLoad()
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Blunt", isDirectory: true)
        session = TypingSession(store: FileStore(directory: folder))
        log.notice("session ready \(self.ms(since: self.made)) ms after load")

        // iOS gives a keyboard no touches where it draws nothing at all, so the gaps between keys get a trace of colour.
        view.backgroundColor = UIColor(white: 0.5, alpha: 0.01)
        for v in [bar, keys] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        height.priority = .required - 1
        NSLayoutConstraint.activate([
            height,
            bar.topAnchor.constraint(equalTo: view.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            barHeight,
            keys.topAnchor.constraint(equalTo: bar.bottomAnchor),
            keys.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keys.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keys.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        keys.onEvent = { [weak self] in self?.send($0) }
        keys.haptics = haptics
        keys.onLanguage = { [weak self] in self?.switchLanguage() }
        keys.onGlobe = { [weak self] view, event in
            if let event { self?.handleInputModeList(from: view, with: event) }
        }
        keys.onCentres = { [weak self] in self?.session.setKeyCentres($0) }
        bar.onPick = { [weak self] in
            self?.haptics.play(.tap)
            self?.send(.pick($0))
        }
        bar.onHold = { [weak self] in self?.offerBlock($0) }
        bar.undo.addAction(UIAction { [weak self] _ in self?.send(.undo) }, for: .touchUpInside)
        bar.options.addAction(UIAction { [weak self] _ in self?.open(.options) }, for: .touchUpInside)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitVerticalSizeClass.self]) { (self: Self, _) in self.redraw() }
        redraw()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        taptic.hasFullAccess = hasFullAccess
        taptic.isOn = session.settings.haptics
        taptic.prepare()
        syncHost()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // The system holds back touches near the screen edges, which makes the bottom row feel late.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
        log.notice("keys showing \(self.ms(since: self.made)) ms after load")
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        saveNow()
    }

    override func textDidChange(_ textInput: UITextInput?) { syncHost() }
    override func selectionDidChange(_ textInput: UITextInput?) { syncHost() }

    // MARK: talking to the session

    private func send(_ event: TypingSession.Event) {
        let output = session.handle(event)
        apply(output)
        if case .swipe = event, output.edits.contains(where: { if case .insert = $0 { true } else { false } }) { haptics.play(.word) }
        if case .swipeProgress = event {} else { dropNote() }
        // After a swipe the other readings of it matter more than the message.
        if case .swipe = event, session.view.slots.contains(where: { $0 != nil }) { said = session.view.status }
        redraw()
        if session.hasUnsavedChanges { saveSoon() }
    }

    private func syncHost() {
        guard session != nil else { return }
        _ = session.handle(.traits(hostTraits))
        apply(session.handle(.hostText(hostText)))
        redraw()
    }

    private func apply(_ output: TypingSession.Output) {
        let proxy = textDocumentProxy
        for edit in output.edits {
            switch edit {
            case .delete(let n): for _ in 0..<n { proxy.deleteBackward() }
            case .insert(let s): proxy.insertText(s)
            case .moveCaret(let n): proxy.adjustTextPosition(byCharacterOffset: n)
            }
        }
        if let wait = output.recheckAfter {
            recheckTimer?.invalidate()
            recheckTimer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.syncHost() }
            }
        }
    }

    private var hostText: HostText {
        let p = textDocumentProxy
        return HostText(before: p.documentContextBeforeInput ?? "", selected: p.selectedText ?? "", after: p.documentContextAfterInput ?? "")
    }

    private var hostTraits: HostTraits {
        let p = textDocumentProxy
        let kind: HostTraits.Kind = switch p.keyboardType ?? .default {
        case .emailAddress: .email
        case .URL, .webSearch: .url
        case .numberPad, .decimalPad, .phonePad, .numbersAndPunctuation, .asciiCapableNumberPad: .number
        default: p.textContentType == .emailAddress ? .email : p.textContentType == .URL ? .url : .text
        }
        return HostTraits(autocap: (p.autocapitalizationType ?? .sentences) != .none, autocorrect: p.autocorrectionType != .no, kind: kind)
    }

    private func switchLanguage() {
        send(.language(session.settings.mode.next))
        saveNow()
    }

    private func saveSoon() {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveNow() }
        }
    }

    private func saveNow() {
        saveTimer?.invalidate()
        guard let session, session.hasUnsavedChanges else { return }
        do { try session.save() } catch { log.error("saving failed: \(error.localizedDescription)") }
    }

    // MARK: drawing

    private var theme: Theme {
        let dark = textDocumentProxy.keyboardAppearance == .dark || traitCollection.userInterfaceStyle == .dark
        return Theme(session.settings, dark: dark, compact: traitCollection.verticalSizeClass == .compact)
    }

    private func redraw() {
        let v = session.view, s = session.settings, theme = theme
        if v.status != said {
            said = v.status
            if !said.isEmpty { showNote(said) }
        }
        barHeight.constant = SuggestionBar.height(compact: traitCollection.verticalSizeClass == .compact)
        bar.show(v.slots, note: note, canUndo: v.canUndo, theme: theme)
        let (label, isAction) = returnKey
        let plan = KeyPlan(KeyPlan.Context(
            layout: s.layout.id, mode: s.mode, layer: v.layer, numberRow: s.numberRow, punctKeys: s.punctKeys,
            kind: hostTraits.kind, needsGlobe: needsInputModeSwitchKey, returnLabel: label, returnIsAction: isAction))
        keys.show(plan, theme: theme, shift: v.shift, options: KeysView.Options(swipe: s.swipe, popups: s.popups, trail: s.trail))
        let keyboard = barHeight.constant + KeysView.height(rows: plan.rows.count, keyHeight: theme.keyHeight)
        let total = panel == nil ? keyboard : max(keyboard, 330)
        if height.constant != total { height.constant = total }
        for v in [bar, keys] as [UIView] { v.isHidden = panel != nil }
        panel?.style(theme)
    }

    private func showNote(_ text: String) {
        note = text
        noteTimer?.invalidate()
        noteTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.dropNote()
                self?.redraw()
            }
        }
    }

    private func dropNote() {
        noteTimer?.invalidate()
        note = nil
    }

    // MARK: Options and Memory

    private func open(_ tab: PanelView.Tab) {
        guard tab != .keys else {
            panel?.removeFromSuperview()
            panel = nil
            return redraw()
        }
        let panel = self.panel ?? {
            let p = PanelView()
            p.frame = view.bounds
            p.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            p.onTab = { [weak self] in self?.open($0) }
            view.addSubview(p)
            self.panel = p
            return p
        }()
        switch tab {
        case .options:
            panel.show(tab, page: OptionsPage(settings: session.settings, theme: theme, hasFullAccess: hasFullAccess) { [weak self] in self?.changeSettings($0) })
        case .memory:
            memoryLanguage = session.settings.mode.languages[0]
            panel.show(tab, page: MemoryPage(theme: theme) { [weak self] in self?.changeMemory($0) })
            showMemory()
        case .keys: break
        }
        redraw()
    }

    private func changeSettings(_ change: (inout Settings) -> Void) {
        var s = session.settings
        change(&s)
        session.settings = s
        taptic.isOn = s.haptics
        saveNow()
        (panel?.page as? OptionsPage)?.update(s)
        redraw()
    }

    private func changeMemory(_ change: MemoryPage.Change) {
        var note = ""
        switch change {
        case .language(let l):
            memoryLanguage = l
            return showMemory()
        case .forgetWord(let w): session.forget(word: w, in: memoryLanguage)
        case .forgetPair(let p): session.forget(pair: p, in: memoryLanguage)
        case .unblock(let w): session.unblock(w)
        case .removeShortcut(let k): session.setShortcut(k, to: nil)
        case .eraseAll:
            do {
                try session.eraseMemory()
                note = "Memory erased."
            } catch {
                note = "Memory could not be erased: \(error.localizedDescription)"
            }
        }
        saveNow()
        showMemory(note: note)
        redraw()
    }

    private func showMemory(note: String = "") {
        (panel?.page as? MemoryPage)?.show(session.memory(of: memoryLanguage), language: memoryLanguage,
                                           languages: session.settings.mode.languages, note: note)
    }

    private var returnKey: (String, Bool) {
        switch textDocumentProxy.returnKeyType ?? .default {
        case .go: ("go", true)
        case .google, .yahoo, .search: ("search", true)
        case .join: ("join", true)
        case .next: ("next", false)
        case .route: ("route", true)
        case .send: ("send", true)
        case .done: ("done", true)
        case .emergencyCall: ("SOS", true)
        case .continue: ("continue", false)
        default: ("return", false)
        }
    }

    // MARK: holding a suggestion

    private func offerBlock(_ slot: Int) {
        guard let item = session.view.slots[slot], let word = item.word, !item.isGhost else { return }
        var actions: [Sheet.Action] = [.init(title: "Never suggest \u{201c}\(word)\u{201d}", id: "sheet.block") { [weak self] in
            self?.session.block(word)
        }]
        if session.settings.mode.languages.contains(where: { session.memory(of: $0).learned.contains { $0.word == word } }) {
            actions.append(.init(title: "Forget \u{201c}\(word)\u{201d}", id: "sheet.forget", destructive: true) { [weak self] in
                self?.session.forget(word: word)
            })
        }
        let sheet = Sheet(title: "\u{201c}\(item.label)\u{201d}", actions: actions, theme: theme) { [weak self] in
            self?.redraw()
            self?.saveSoon()
        }
        sheet.frame = view.bounds
        sheet.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(sheet)
    }

    private func ms(since t: CFTimeInterval) -> Int { Int((CACurrentMediaTime() - t) * 1000) }
}
