import Foundation

/// The engines of a mode, and how their answers are weighed against each other.
/// In English or French there is one engine and every answer is its own.
/// In en+fr both answer, and how French the last few words look decides how much each one counts.
final class Mix {
    let mode: Mode
    let engines: [Engine]
    let closingMarks: Set<Character>
    let elisions: Set<String>

    init(_ mode: Mode, engines: [Engine]) {
        precondition(engines.map(\.pack.language) == mode.languages)
        self.mode = mode
        self.engines = engines
        closingMarks = engines.reduce(into: []) { $0.formUnion($1.rules.closingMarks) }
        elisions = engines.reduce(into: []) { $0.formUnion($1.rules.elisions) }
    }

    /// The language of a one-language mode.
    var only: Language? { engines.count == 1 ? engines[0].pack.language : nil }

    func engine(_ language: Language) -> Engine { engines.first { $0.pack.language == language }! }

    // MARK: how French the text looks

    // Tuned on the bilingual benchmark. The mixed sentences gain a point or two from `limit`; nothing else moves much.
    private enum Tuning {
        /// The most one word can say about the language, in nats.
        static let cap = 3.0
        /// How much of what the earlier words said is left after each word.
        static let decay = 0.7
        /// The most all of them together can say, so that two or three words of the other language turn it.
        static let limit = 4.5
    }

    struct Lean: Equatable {
        /// Log-odds that the text is French. 0 is unsure.
        var odds = 0.0

        /// Unsure counts as English.
        var language: Language { odds > 0 ? .fr : .en }

        /// ln P(language)
        func weight(_ language: Language) -> Double {
            let toward = language == .fr ? odds : -odds
            return -log1p(exp(-toward))
        }
    }

    struct Context {
        var lean: Lean
        var each: [Engine.Context]
        var previous: Previous { each[0].previous }
    }

    func context(_ previous: Previous, _ lean: Lean = Lean()) -> Context {
        Context(lean: lean, each: engines.map { $0.context(previous) })
    }

    /// Reads the words of a stretch of text, oldest first. Only the last few count for much.
    func lean(after text: Substring) -> Lean {
        guard only == nil else { return Lean() }
        var lean = Lean(), previous = Previous.sentenceStart, word = ""
        func take() {
            guard !word.isEmpty else { return }
            for piece in pieces(normalise(word)) {
                lean.odds = min(Tuning.limit, max(-Tuning.limit, Tuning.decay * lean.odds + evidence(piece, context(previous))))
                previous = .word(piece)
            }
            word = ""
        }
        for ch in text {
            if ch.isWordCharacter || ch.isApostrophe && !word.isEmpty || ch == "-" && !word.isEmpty {
                word.append(ch)
            } else {
                take()
                if ch.endsSentence || ch.isNewline { previous = .sentenceStart }
            }
        }
        take()
        return lean
    }

    /// "c'est" is read as c' then est.
    private func pieces(_ word: String) -> [String] {
        let (elision, rest) = splitElisions(word)
        guard let elision, !rest.isEmpty else { return [word] }
        return [elision, rest]
    }

    /// How much likelier a word is in French than in English here, in nats.
    private func evidence(_ word: String, _ c: Context) -> Double {
        let en = engines[0].dictionaryLogProbability(of: word, c.each[0]), fr = engines[1].dictionaryLogProbability(of: word, c.each[1])
        switch (en, fr) {
        case let (en?, fr?): return min(Tuning.cap, max(-Tuning.cap, fr - en))
        case (nil, .some): return Tuning.cap
        case (.some, nil): return -Tuning.cap
        case (nil, nil): return 0
        }
    }

    /// The language a word belongs to here: its own odds in each language, added to the lean of the words before it.
    func language(of word: String, _ c: Context) -> Language {
        if let only { return only }
        if splitElisions(word).elision != nil { return .fr }
        return Lean(odds: c.lean.odds + evidence(word, c)).language
    }

    /// The rules for whatever comes next.
    func rules(_ lean: Lean) -> LanguageRules { engine(only ?? lean.language).rules }

    // MARK: vocabulary

    func inDictionary(_ word: String) -> Bool { engines.contains { $0.inDictionary(word) } }
    func isKnown(_ word: String) -> Bool { engines.contains { $0.isKnown(word) } }

    /// A word English knows whole keeps its apostrophe: c'mon is not c' and mon.
    func splitElisions(_ word: String) -> (elision: String?, rest: String) {
        if only == nil, engine(.en).isKnown(normalise(word)) { return (nil, word) }
        return engine(only ?? .fr).splitElisions(word)
    }

    // MARK: answers

    /// Each engine's candidates, and all of them weighed together.
    struct Suggestions {
        var merged: [Candidate]
        var each: [[Candidate]]
    }

    func suggest(_ typed: String, _ c: Context, limit: Int = Engine.field) -> Suggestions {
        let each = engines.indices.map { engines[$0].suggest(typed, c.each[$0], limit: limit) }
        return Suggestions(merged: merge(each, c.lean, limit: limit), each: each)
    }

    func predict(_ c: Context, limit: Int = 3) -> [Candidate] {
        merge(engines.indices.map { engines[$0].predict(c.each[$0], limit: limit) }, c.lean, limit: limit)
    }

    func decodeSwipe(_ points: [Point], _ c: Context, limit: Int = 6) -> [Candidate] {
        merge(engines.indices.map { engines[$0].decodeSwipe(points, c.each[$0], limit: limit) }, c.lean, limit: limit)
    }

    /// A word both languages offer counts once, with the chances of both readings added.
    private func merge(_ lists: [[Candidate]], _ lean: Lean, limit: Int) -> [Candidate] {
        if lists.count == 1 { return lists[0] }
        var merged: [Candidate] = [], at: [String: Int] = [:]
        for (engine, list) in zip(engines, lists) {
            let weight = lean.weight(engine.pack.language)
            for var candidate in list {
                candidate.score += weight
                guard let i = at[candidate.word] else {
                    at[candidate.word] = merged.count
                    merged.append(candidate)
                    continue
                }
                let (a, b) = (merged[i].score, candidate.score)
                let total = max(a, b) + log1p(exp(-abs(a - b)))
                if b > a { merged[i] = candidate }
                merged[i].score = total
            }
        }
        let order = merged.indices.sorted { merged[$0].score != merged[$1].score ? merged[$0].score > merged[$1].score : $0 < $1 }
        return order.prefix(limit).map { merged[$0] }
    }

    /// In en+fr a word that is real in either language is never replaced, except for an English apostrophe
    /// (dont, cant) in what reads as English. Otherwise a fix is made only when the language it comes from
    /// would make it, and it is the likeliest fix of both.
    func decide(_ typed: String, _ c: Context, _ autocorrect: Settings.Autocorrect, _ s: Suggestions? = nil) -> Decision {
        let s = s ?? suggest(typed, c)
        let decisions = engines.indices.map { engines[$0].decide(typed, c.each[$0], autocorrect, candidates: s.each[$0]) }
        if only != nil { return decisions[0] }
        let t = normalise(typed), english = decisions[0]
        if english.changed, english.why == "apostrophe", c.lean.language == .en { return english }
        if let known = engines.first(where: { $0.isKnown(t) }) {
            return Decision(word: typed, changed: false, why: "a word in \(known.pack.language.name)")
        }
        let changed = decisions.filter(\.changed)
        if changed.isEmpty { return decisions[c.lean.language == .en ? 0 : 1] }
        guard let top = s.merged.first(where: { $0.kind == .correction || $0.kind == .respelling }),
              let fix = changed.first(where: { $0.word == top.word }) else {
            return Decision(word: typed, changed: false, why: "could be English or French")
        }
        return fix
    }
}
