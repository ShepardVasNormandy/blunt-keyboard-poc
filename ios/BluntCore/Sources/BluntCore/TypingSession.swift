import Foundation

/// Decides what every key press means. The shell reports what the fingers and the host did,
/// applies the edits that come back, and draws `view`.
/// Not thread-safe: use it from the main thread.
public final class TypingSession {
    public enum Event {
        case character(Character)
        case space, `return`, backspace, backspaceWord, shift
        case layer(ViewState.Layer)
        /// Points in key widths, in the same space as `setKeyCentres`.
        case swipe([Point])
        case swipeProgress([Point])
        /// A tap on one of the three suggestions.
        case pick(Int)
        case moveCaret(Int)
        case undo
        case hostText(HostText)
        case traits(HostTraits)
        case language(Mode)
    }

    public struct Output: Equatable {
        public var edits: [Edit] = []
        /// When set, send the host's current text again after this many seconds.
        public var recheckAfter: TimeInterval?
    }

    public private(set) var view = ViewState()

    public var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            unsavedSettings = true
            if settings.mode != oldValue.mode { changeMode() }
            else if settings.layout.id != oldValue.layout.id { useIdealCentres() }
            refresh()
        }
    }

    private let store: Store
    private let loadPack: (Language) throws -> LanguagePack
    private let clock: () -> Date

    private(set) var mix: Mix
    private(set) var shortcuts: [String: String]
    private var unsavedSettings = false, unsavedShortcuts = false
    private var unsavedMemory: Set<Language> = []

    private var text = TextMirror()
    private var traits = HostTraits()

    /// Something the keyboard inserted on its own, so one delete can take it back.
    private struct Insertion {
        enum Kind { case correction, casing, shortcut, swipe, pick }
        var kind: Kind
        var from: Int
        var start: Int
        var text: String
        var original: String?
        var caret: Int
        var previous: Previous
        var word: String
        /// The memory it was learned in.
        var language: Language
        var alternatives: [String] = []
    }
    /// A word the person just restored: leave it alone next time.
    private struct Restored {
        var start: Int
        var text: String
        var wasCasing: Bool
    }
    private enum LastKey { case none, character, space, enter, back, shift, swipe, pick }

    private var last: Insertion?
    private var restored: Restored?
    /// Caret position right after a space the keyboard added.
    private var autoSpace: Int?
    private var lastKey = LastKey.none
    private var shiftIsAutomatic = false
    private var shiftTappedAt = Date.distantPast
    /// Where the person switched an automatic capital off.
    private var noCapitalAt: Int?

    private enum Choice {
        case alternative(String), prediction(String), word(String), shortcut(String), verbatim
    }
    private var choices: [Choice?] = [nil, nil, nil]

    public init(
        store: Store,
        loadPack: @escaping (Language) throws -> LanguagePack = LanguagePack.bundled,
        clock: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.loadPack = loadPack
        self.clock = clock
        let decoder = JSONDecoder()
        settings = store.read("settings").flatMap { try? decoder.decode(Settings.self, from: $0) } ?? Settings()
        shortcuts = store.read("shortcuts").flatMap { try? decoder.decode([String: String].self, from: $0) } ?? ["omw": "on my way"]
        mix = Mix(settings.mode, engines: settings.mode.languages.map { Engine(pack: LanguagePack(emptyFor: $0)) })
        loadMode()
        refresh()
    }

    public func handle(_ event: Event) -> Output {
        var output = Output()
        text.begin()
        switch event {
        case .character(let ch): type(ch)
        case .space: space()
        case .return: newline()
        case .backspace: backspace()
        case .backspaceWord: backspaceWord()
        case .shift: tapShift()
        case .layer(let layer): view.layer = layer
        case .swipe(let points): swipe(points)
        case .swipeProgress(let points): preview(points); return output
        case .pick(let slot): pick(slot)
        case .moveCaret(let steps):
            text.move(steps)
            last = nil
            autoSpace = nil
        case .undo: restoreLast()
        case .hostText(let host):
            let wasAfter = text.after, hadSelection = text.selected
            switch text.receive(host, at: clock()) {
            case .unclear:
                output.recheckAfter = TextMirror.settleTime + 0.01
                return output
            case .same:
                if text.after == wasAfter, text.selected == hadSelection { return output }
            case .longer(let by): shiftPositions(by)
            case .external:
                last = nil
                restored = nil
                autoSpace = nil
            }
        case .traits(let new):
            guard new != traits else { return output }
            if new.kind == .number, traits.kind != .number { view.layer = .numbers }
            traits = new
        case .language(let mode):
            settings.mode = mode
        }
        refresh()
        output.edits = text.finish(at: clock())
        return output
    }

    /// Letter centres as drawn, in key widths. Until this is called the layout's ideal ones are used.
    public func setKeyCentres(_ centres: [Character: Point]) {
        let order = settings.layout.rows.joined()
        let letters: [(letter: UInt16, at: Point)] = order.compactMap { ch in
            guard let at = centres[ch], let unit = ch.utf16.first, isSwipeLetter(unit) else { return nil }
            return (unit, at)
        }
        for engine in mix.engines { engine.setCentres(letters) }
    }

    private func useIdealCentres() { setKeyCentres(settings.layout.idealCentres()) }

    // MARK: saving and languages

    public var hasUnsavedChanges: Bool { unsavedSettings || unsavedShortcuts || !unsavedMemory.isEmpty }

    /// Writes what changed. Call it a moment after typing pauses and when the keyboard goes away.
    public func save() throws {
        let encoder = JSONEncoder()
        for language in unsavedMemory.sorted(by: { $0.rawValue < $1.rawValue }) {
            try store.write(encoder.encode(mix.engine(language).memory), Self.memoryKey(language))
            unsavedMemory.remove(language)
        }
        if unsavedSettings {
            try store.write(encoder.encode(settings), "settings")
            unsavedSettings = false
        }
        if unsavedShortcuts {
            try store.write(encoder.encode(shortcuts), "shortcuts")
            unsavedShortcuts = false
        }
    }

    private static func memoryKey(_ language: Language) -> String { "memory.\(language.rawValue)" }

    private func changeMode() {
        say("")
        last = nil
        restored = nil
        view.layer = .letters
        loadMode()
    }

    /// An engine the new mode still uses is kept as it is. One it drops has its memory written first.
    private func loadMode() {
        let mode = settings.mode
        for engine in mix.engines where !mode.languages.contains(engine.pack.language) && unsavedMemory.contains(engine.pack.language) {
            let language = engine.pack.language
            do { try store.write(JSONEncoder().encode(engine.memory), Self.memoryKey(language)) }
            catch { say("What was learned in \(language.name) could not be saved.") }
            unsavedMemory.remove(language)
        }
        mix = Mix(mode, engines: mode.languages.map { language in
            if let kept = mix.engines.first(where: { $0.pack.language == language && $0.pack.count > 0 }) { return kept }
            let memory = store.read(Self.memoryKey(language)).flatMap { try? JSONDecoder().decode(Memory.self, from: $0) } ?? Memory()
            do {
                return Engine(pack: try loadPack(language), memory: memory)
            } catch {
                say("The \(language.name) dictionary did not load, so there are no suggestions.")
                return Engine(pack: LanguagePack(emptyFor: language), memory: memory)
            }
        })
        useIdealCentres()
    }

    private func remember(in language: Language, _ change: (inout Memory) -> Void) {
        mix.engine(language).update(change)
        unsavedMemory.insert(language)
    }

    // MARK: what the host asks for

    /// Address bars, e-mail fields and fields that switch correction off get a keyboard that keeps its hands off.
    private var quiet: Bool { !traits.autocorrect || traits.kind == .email || traits.kind == .url }
    private var autocorrect: Settings.Autocorrect { quiet ? .off : settings.autocorrect }
    private var autoCap: Bool { settings.autoCap && traits.autocap && !quiet }

    // MARK: reading the text

    private struct Word {
        var text: String
        var start: Int
    }

    private func wordBefore() -> Word? {
        guard text.selected.isEmpty else { return nil }
        let tail = mix.splitElisions(text.before.trailingWord).rest
        return tail.isEmpty ? nil : Word(text: tail, start: text.caret - tail.utf16.count)
    }

    /// Addresses, handles, paths and anything with a dot or digit inside: never touched.
    private func isSpecial(_ w: Word) -> Bool {
        let lead = text.before[..<text.index(w.start)].trailing { !$0.isWhitespace }
        return lead.contains { "@#/\\:_.".contains($0) || $0.isASCIIDigit } || w.text.contains(where: \.isASCIIDigit)
    }

    /// The word that gives context to whatever starts at `start`.
    private func previous(_ start: Int) -> Previous {
        let s = text.before[..<text.index(start)].suffix(80)
        if s.allSatisfy(\.isWhitespace) || s.endsLine { return .sentenceStart }
        let (elision, rest) = mix.splitElisions(s.trailingWord)
        if let elision, rest.isEmpty { return .word(elision) }
        let closing = mix.closingMarks
        let t = s.dropTrailing { $0.isWhitespace || closing.contains($0) }
        guard let end = t.last, !end.endsSentence else { return .sentenceStart }
        let clause = t.dropTrailing { ",;:-\u{2013}\u{2014}".contains($0) }
        let compound = normalise(String(clause.trailing { $0.isWordCharacter || $0.isApostrophe || $0 == "-" }))
        if compound.contains("-"), mix.inDictionary(compound) { return .word(compound) }
        let word = mix.splitElisions(clause.trailingWord).rest
        return word.isEmpty ? .unknown : .word(normalise(word))
    }

    private var atSentenceStart: Bool {
        let b = text.before
        if b.allSatisfy(\.isWhitespace) || b[...].endsLine { return true }
        let t = b[...].dropTrailing { $0 == " " || $0 == "\t" }
        let closing = mix.closingMarks
        return t.endIndex < b.endIndex && t.dropTrailing { closing.contains($0) }.last?.endsSentence == true
    }

    // MARK: which language

    /// How French the words before `position` look. Only en+fr reads them.
    private func lean(before position: Int) -> Mix.Lean {
        mix.only != nil ? Mix.Lean() : mix.lean(after: text.before[..<text.index(position)].suffix(120))
    }

    private func context(_ start: Int) -> Mix.Context { mix.context(previous(start), lean(before: start)) }

    private func language(of word: String, _ context: @autoclosure () -> Mix.Context) -> Language {
        mix.only ?? mix.language(of: word, context())
    }

    // MARK: capitals

    /// Gives a candidate the capitals of what the person typed: Tomorow -> Tomorrow, TEH -> THE.
    private func matchCase(_ typed: String, _ word: String) -> String {
        if typed.count > 1, typed == typed.uppercased(), typed != typed.lowercased() { return word.uppercased() }
        return typed.first?.isUppercase == true ? capitalise(word) : word
    }

    /// How a dictionary word is written on its own: your form, then names if that option is on.
    private func cased(_ word: String, _ language: Language) -> String {
        let engine = mix.engine(language)
        if let own = engine.memory.form(word) { return own }
        let always = engine.rules.alwaysCapital.map { word == $0 || word.hasPrefix($0 + "'") } ?? false
        return settings.properNouns || always ? engine.casedForm(word) : word
    }

    /// A word about to be inserted whole (swipe, prediction): apply names, then the shift key.
    private func styled(_ word: String, _ language: Language) -> String {
        switch view.shift {
        case .lock: cased(word, language).uppercased()
        case .once: capitalise(cased(word, language))
        case .off: cased(word, language)
        }
    }

    // MARK: learning

    private func learn(_ word: String, after previous: Previous, written: String? = nil, in language: Language) {
        let engine = mix.engine(language)
        guard settings.learn, !quiet, engine.pack.count > 0, word.contains(where: \.isLetter), word.utf16.count <= 30 else { return }
        let wasKnown = engine.isKnown(word)
        // Capitals are learned only from the middle of a sentence, never from its first word, and not from shouting.
        var form: String?
        if let written, written != word, previous != .sentenceStart, engine.casedForm(word) != written,
           written != written.uppercased() || written.count <= 4 {
            form = written
        }
        remember(in: language) { $0.seen(word, after: previous.word, form: form, at: clock()) }
        if !wasKnown, engine.isKnown(word) { sayLearned(engine.memory.form(word) ?? word) }
    }

    /// A swiped "c'est" is learned as "c'" and then "est", as if each was typed.
    private func pieces(_ word: String, after previous: Previous) -> [(word: String, previous: Previous)] {
        let (elision, rest) = mix.splitElisions(word)
        guard let elision, !rest.isEmpty, !mix.inDictionary(word) else { return [(word, previous)] }
        return [(elision, previous), (rest, .word(elision))]
    }

    private func learnPieces(_ word: String, after previous: Previous, in language: Language) {
        for piece in pieces(word, after: previous) { learn(piece.word, after: piece.previous, in: language) }
    }

    private func unlearn(_ word: String, after previous: Previous, in language: Language) {
        let pieces = pieces(word, after: previous)
        remember(in: language) { memory in
            for piece in pieces { memory.unsee(piece.word, after: piece.previous.word) }
        }
    }

    /// The part of "j'ai" that is learned, and what it follows.
    private func lastPart(_ written: String, after previous: Previous) -> (written: String, previous: Previous) {
        let (elision, rest) = mix.splitElisions(written)
        guard let elision, !rest.isEmpty else { return (written, previous) }
        return (rest, .word(elision))
    }

    private func say(_ status: String) { view.status = status }
    private func sayLearned(_ word: String) { say("Learned \u{201c}\(word)\u{201d}. Edit or forget it in Memory.") }

    // MARK: finishing a tapped word

    /// A word is ended by space, punctuation, return or a swipe. May replace it.
    private func finish(_ w: Word) {
        let lower = normalise(w.text)
        let previous = previous(w.start)
        let context = mix.context(previous, lean(before: w.start))
        let wasRestored = restored.flatMap { $0.start == w.start && $0.text == w.text ? $0 : nil }
        restored = nil
        last = nil

        if let wasRestored {
            // Restoring a word and committing it again is an instruction: leave this one alone from now on.
            let language = language(of: lower, context)
            remember(in: language) { $0.keep(lower, form: wasRestored.wasCasing || previous != .sentenceStart ? w.text : nil, at: clock()) }
            say("Kept \u{201c}\(w.text)\u{201d}. It will not be changed again. Forget it in Memory to undo that.")
            learn(lower, after: previous, written: w.text, in: language)
            return
        }

        var out = w.text, kind = Insertion.Kind.correction, why = ""
        if let shortcut = shortcuts[lower] {
            out = matchCase(w.text, shortcut)
            kind = .shortcut
            why = "shortcut"
        } else if !isSpecial(w) {
            let decision = mix.decide(w.text, context, autocorrect)
            if decision.changed {
                out = matchCase(w.text, cased(decision.word, language(of: decision.word, context)))
                why = decision.why
            } else if w.text == lower, !quiet {
                let language = language(of: lower, context)
                out = cased(lower, language)
                kind = .casing
                why = mix.engine(language).memory.form(lower) == nil ? "name" : "your spelling"
            }
        }

        let part = kind == .shortcut ? (written: out, previous: previous) : lastPart(out, after: previous)
        let language = language(of: normalise(out), context)
        if out != w.text {
            text.replace(from: w.start, with: out)
            last = Insertion(kind: kind, from: w.start, start: w.start, text: out, original: w.text, caret: text.caret,
                             previous: part.previous, word: normalise(part.written), language: language)
            say("\(w.text) \u{2192} \(out) \u{b7} \(why)")
        }
        if kind != .shortcut { learn(normalise(part.written), after: part.previous, written: part.written, in: language) }
    }

    private var liveInsertion: Insertion? {
        guard let last, text.selected.isEmpty, text.caret == last.caret,
              text.text(from: last.start).hasPrefix(last.text) else { return nil }
        return last
    }

    /// Takes back the keyboard's last insertion: a correction goes back to what was typed,
    /// a swiped or picked word disappears.
    @discardableResult private func restoreLast() -> Bool {
        guard let live = liveInsertion else { return false }
        last = nil
        autoSpace = nil
        if live.kind != .shortcut { unlearn(live.word, after: live.previous, in: live.language) }
        text.replace(from: live.from, with: live.original ?? "")
        if let original = live.original, live.kind == .correction || live.kind == .casing {
            restored = Restored(start: live.from, text: original, wasCasing: live.kind == .casing)
            say("Put \u{201c}\(original)\u{201d} back. Press space to keep it for good.")
        } else {
            say("")
        }
        return true
    }

    private func shiftPositions(_ by: Int) {
        last?.from += by
        last?.start += by
        last?.caret += by
        restored?.start += by
        autoSpace? += by
        noCapitalAt? += by
    }

    // MARK: keys

    private func type(_ ch: Character) {
        let word = wordBefore()
        if ch.isWordCharacter || ch.isApostrophe && word != nil {
            text.insert(String(ch))
            last = nil
            autoSpace = nil
            if view.shift == .once { view.shift = .off }
        } else {
            if let word { finish(word) }
            var finished = word == nil ? nil : last
            // Punctuation after a swiped or picked word goes before the space the keyboard added.
            let isMark = ".,!?;:".contains(ch)
            let follows = autoSpace == text.caret && text.selected.isEmpty && text.before.hasSuffix(" ")
                && (isMark || ")]}%\u{201d}".contains(ch))
            if follows {
                let afterMark = text.before.dropLast().last.map { ".,!?;:".contains($0) } ?? false
                if !mix.rules(lean(before: text.caret)).spacedMarks.contains(ch) || afterMark { text.replace(from: text.caret - 1, with: "") }
            }
            text.insert(String(ch))
            autoSpace = nil
            if follows, isMark {
                text.insert(" ")
                autoSpace = text.caret
            }
            finished?.caret = text.caret // delete right after "teh." still restores teh
            last = finished
        }
        lastKey = .character
    }

    private func space() {
        if let word = wordBefore() {
            finish(word)
            text.insert(" ")
            last?.caret = text.caret
            autoSpace = nil
        } else if autoSpace == text.caret, text.selected.isEmpty {
            autoSpace = nil // the space is already there; the tap makes it a deliberate one
        } else if settings.doubleSpace, lastKey == .space, text.selected.isEmpty, text.before.last == " ",
                  let end = text.before.dropLast().last, end.isWordCharacter || "\"'\u{2019})]".contains(end) {
            text.replace(from: text.caret - 1, with: ". ")
            last = nil
        } else {
            text.insert(" ")
            last = nil
        }
        lastKey = .space
        view.layer = .letters // back to letters after a number or symbol, as phones do
    }

    private func newline() {
        if let word = wordBefore() { finish(word) }
        text.insert("\n")
        last = nil
        autoSpace = nil
        lastKey = .enter
        view.layer = .letters
    }

    private func backspace() {
        if !restoreLast() {
            text.deleteBackward()
            last = nil
            autoSpace = nil
        }
        lastKey = .back
    }

    private func backspaceWord() {
        let remaining = text.before[...].dropTrailing(while: \.isWhitespace).dropTrailing { !$0.isWhitespace }
        if text.selected.isEmpty, !text.before.allSatisfy(\.isWhitespace) {
            text.replace(from: remaining.utf16.count, with: "")
        } else {
            text.deleteBackward()
        }
        last = nil
        autoSpace = nil
        lastKey = .back
    }

    private func tapShift() {
        let now = clock()
        let doubleTap = lastKey == .shift && now.timeIntervalSince(shiftTappedAt) < 0.35
        shiftTappedAt = now
        lastKey = .shift
        switch view.shift {
        case .lock: view.shift = .off
        case _ where doubleTap: view.shift = .lock
        case .once:
            if shiftIsAutomatic { noCapitalAt = text.caret } // "no capital here" is respected until the caret moves
            view.shift = .off
        case .off: view.shift = .once
        }
        shiftIsAutomatic = false
    }

    /// Capital at the start of a sentence, unless the person just switched it off right here.
    private func updateShift() {
        if view.shift == .lock { return }
        if noCapitalAt != text.caret { noCapitalAt = nil }
        if autoCap, noCapitalAt == nil, atSentenceStart {
            if view.shift == .off {
                view.shift = .once
                shiftIsAutomatic = true
            }
        } else if shiftIsAutomatic, view.shift == .once {
            view.shift = .off
            shiftIsAutomatic = false
        }
    }

    // MARK: whole words: swipes and picks

    private func insertWord(_ word: String, _ kind: Insertion.Kind, alternatives: [String] = []) {
        let previous = previous(text.caret)
        let from = text.caret
        let language = language(of: word, mix.context(previous, lean(before: from)))
        let afterElision = mix.splitElisions(text.before.trailingWord)
        let touches = text.before.last.map { $0.isWhitespace || "([{\u{201c}\u{2018}\"'-\u{2013}\u{2014}/".contains($0) } ?? true
            || afterElision.elision != nil && afterElision.rest.isEmpty
        let lead = touches ? "" : " "
        let written = styled(word, language)
        text.insert(lead + written)
        addSpace(after: word)
        last = Insertion(kind: kind, from: from, start: from + lead.utf16.count, text: written, caret: text.caret,
                         previous: previous, word: word, language: language, alternatives: alternatives)
        if view.shift == .once { view.shift = .off }
        learnPieces(word, after: previous, in: language)
    }

    /// Nothing goes between an elision and its word.
    private func addSpace(after word: String) {
        if mix.elisions.contains(word) {
            autoSpace = nil
        } else {
            text.insert(" ")
            autoSpace = text.caret
        }
    }

    private func swipe(_ points: [Point]) {
        if let word = wordBefore() {
            finish(word)
            text.insert(" ")
        }
        lastKey = .swipe
        let found = mix.decodeSwipe(points, context(text.caret)).map(\.word)
        guard let word = found.first else { return say("No word matches that swipe.") }
        insertWord(word, .swipe, alternatives: Array(found.dropFirst()))
        if let last { say("Swiped \u{201c}\(last.text)\u{201d} \u{b7} delete removes it") }
    }

    private func preview(_ points: [Point]) {
        let context = context(text.caret)
        guard let word = mix.decodeSwipe(points, context, limit: 1).first?.word else { return }
        view.slots = [nil, ViewState.Slot(label: styled(word, language(of: word, context)), isGhost: true), nil]
        choices = [nil, nil, nil]
    }

    private func pick(_ slot: Int) {
        guard choices.indices.contains(slot), let choice = choices[slot] else { return }
        switch choice {
        case .alternative(let word):
            guard var live = liveInsertion else { return }
            let language = language(of: word, mix.context(live.previous, lean(before: live.start)))
            let written = matchCase(live.text, cased(word, language))
            unlearn(live.word, after: live.previous, in: live.language)
            text.replace(from: live.start, with: written)
            addSpace(after: word)
            live.alternatives = [live.word] + live.alternatives.filter { $0 != word }
            live.word = word
            live.text = written
            live.caret = text.caret
            live.language = language
            last = live
            learnPieces(word, after: live.previous, in: language)
            say("Changed to \u{201c}\(written)\u{201d}.")
        case .prediction(let word):
            insertWord(word, .pick)
        case .word(let word):
            complete { (matchCase($0.text, cased(word, language(of: word, context($0.start)))), .pick) }
        case .shortcut(let expansion):
            complete { _ in (expansion, .shortcut) }
        case .verbatim:
            complete { w in
                let lower = normalise(w.text)
                if !mix.inDictionary(lower) {
                    remember(in: language(of: lower, context(w.start))) { $0.keep(lower, form: previous(w.start) == .sentenceStart ? nil : w.text, at: clock()) }
                    sayLearned(w.text)
                }
                return (w.text, .pick)
            }
        }
        lastKey = .pick
    }

    /// Replaces the word being typed with a suggestion.
    private func complete(_ replacement: (Word) -> (String, Insertion.Kind)) {
        guard let w = wordBefore() else { return }
        let previous = previous(w.start)
        let (written, kind) = replacement(w)
        let part = kind == .shortcut ? (written: written, previous: previous) : lastPart(written, after: previous)
        let language = language(of: normalise(written), context(w.start))
        text.replace(from: w.start, with: written)
        addSpace(after: normalise(written))
        last = Insertion(kind: kind, from: w.start, start: w.start, text: written, original: w.text, caret: text.caret,
                         previous: part.previous, word: normalise(part.written), language: language)
        restored = nil
        if kind != .shortcut { learn(normalise(part.written), after: part.previous, written: written == w.text ? part.written : nil, in: language) }
    }

    // MARK: suggestions

    private func refresh() {
        updateShift()
        let offers = suggestions()
        view.slots = offers.map { $0?.0 }
        choices = offers.map { $0?.1 }
        view.canUndo = liveInsertion.map { $0.original != nil && $0.kind != .pick } ?? false
    }

    private typealias Offer = (ViewState.Slot, Choice)

    private func suggestions() -> [Offer?] {
        func offer(_ word: String, _ label: String, _ choice: Choice, primary: Bool = false) -> Offer {
            (ViewState.Slot(label: label, word: word, isPrimary: primary), choice)
        }
        func spread(_ offers: [Offer]) -> [Offer?] {
            let o = offers.map(Optional.some) + [nil, nil, nil]
            return [o[1], o[0], o[2]]
        }

        if let live = liveInsertion, live.kind == .swipe, !live.alternatives.isEmpty {
            let context = mix.context(live.previous, lean(before: live.start))
            return spread(live.alternatives.prefix(3).map { offer($0, matchCase(live.text, cased($0, language(of: $0, context))), .alternative($0)) })
        }
        guard let w = wordBefore() else {
            guard text.selected.isEmpty else { return [nil, nil, nil] }
            let context = context(text.caret)
            return spread(mix.predict(context).map { offer($0.word, styled($0.word, language(of: $0.word, context)), .prediction($0.word)) })
        }
        if text.after.first?.isWordCharacter == true { return [nil, nil, nil] }

        let lower = normalise(w.text)
        let context = context(w.start)
        let special = isSpecial(w)
        let found = special ? nil : mix.suggest(w.text, context)
        let candidates = found?.merged ?? []
        var used: Set<String> = [lower]
        var left: Offer?, middle: Offer?
        let verbatim: Offer = (ViewState.Slot(label: "\u{201c}\(w.text)\u{201d}"), .verbatim)

        if let shortcut = shortcuts[lower] {
            let label = matchCase(w.text, shortcut)
            middle = (ViewState.Slot(label: label, isPrimary: true), .shortcut(label))
            left = verbatim
        } else if !special {
            let wasRestored = restored.map { $0.start == w.start && $0.text == w.text } ?? false
            let decision = wasRestored ? nil : mix.decide(w.text, context, autocorrect, found)
            if let decision, decision.changed {
                left = verbatim
                middle = offer(decision.word, matchCase(w.text, cased(decision.word, language(of: decision.word, context))), .word(decision.word), primary: true)
                used.insert(decision.word)
            } else if !mix.isKnown(lower) {
                left = verbatim
            }
        }

        var offers = candidates.filter { used.insert($0.word).inserted }
            .map { offer($0.word, matchCase(w.text, cased($0.word, language(of: $0.word, context))), .word($0.word)) }[...]
        if middle == nil { middle = offers.popFirst() }
        if left == nil { left = offers.popFirst() }
        return [left, middle, offers.popFirst()]
    }

    // MARK: the Memory panel

    /// The memory of the mode's first language.
    public var memory: MemorySummary { memory(of: settings.mode.languages[0]) }

    /// One of the current mode's languages.
    public func memory(of language: Language) -> MemorySummary {
        let engine = mix.engine(language)
        return MemorySummary(engine.memory, shortcuts: shortcuts, inDictionary: engine.inDictionary)
    }

    /// With no language, the change is made in every language of the mode.
    public func forget(word: String, in language: Language? = nil) { edit(language) { $0.forget(word) } }
    public func forget(pair: MemorySummary.Pair, in language: Language? = nil) { edit(language) { $0.forgetPair(pair.previous, pair.word) } }
    public func block(_ word: String) {
        edit(nil) { $0.block(word) }
        say("\u{201c}\(word)\u{201d} will not be suggested again. Undo it in Memory.")
    }
    public func unblock(_ word: String, in language: Language? = nil) { edit(language) { $0.unblock(word) } }

    /// nil removes it.
    public func setShortcut(_ key: String, to expansion: String?) {
        shortcuts[normalise(key)] = expansion
        unsavedShortcuts = true
        refresh()
    }

    /// Erases what was learned in every language, and the shortcuts, at once.
    public func eraseMemory() throws {
        shortcuts = [:]
        unsavedShortcuts = true
        for engine in mix.engines { remember(in: engine.pack.language) { $0 = Memory() } }
        last = nil
        restored = nil
        refresh()
        try save()
        for language in Language.allCases where !mix.mode.languages.contains(language) {
            try store.write(JSONEncoder().encode(Memory()), Self.memoryKey(language))
        }
    }

    private func edit(_ language: Language?, _ change: (inout Memory) -> Void) {
        for language in language.map({ [$0] }) ?? settings.mode.languages { remember(in: language, change) }
        refresh()
    }
}

// MARK: characters

extension Character {
    /// A letter or a number, the way \p{L} and \p{N} see it.
    var isWordCharacter: Bool {
        switch unicodeScalars.first!.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber: true
        default: false
        }
    }
    var isApostrophe: Bool { self == "'" || self == "\u{2019}" }
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
    var endsSentence: Bool { self == "." || self == "!" || self == "?" || self == "\u{2026}" }
}

extension BidirectionalCollection where Element == Character, SubSequence == Substring {
    func trailing(while matches: (Character) -> Bool) -> Substring {
        self[(lastIndex { !matches($0) }.map { index(after: $0) } ?? startIndex)...]
    }
    func dropTrailing(while matches: (Character) -> Bool) -> Substring {
        self[..<(lastIndex { !matches($0) }.map { index(after: $0) } ?? startIndex)]
    }
    /// Letters, numbers and apostrophes up to the end, starting with a letter or number.
    var trailingWord: String { String(trailing { $0.isWordCharacter || $0.isApostrophe }.drop { $0.isApostrophe }) }
    var endsLine: Bool { dropTrailing { $0 == " " || $0 == "\t" }.last?.isNewline == true }
}
