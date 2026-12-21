import Foundation

// Scores are natural-log probabilities ("nats"). A typing slip costs a few nats, a word's
// likelihood in context is worth a few nats, and the two are simply added.

/// What comes before the word being typed.
package enum Previous: Equatable {
    case sentenceStart
    case word(String)
    case unknown

    var word: String? { if case .word(let w) = self { w } else { nil } }
}

package struct Candidate: Equatable {
    enum Kind: String {
        case exact, correction, completion, prediction, swipe
        /// The letters as typed, with the accents, apostrophe or hyphen put in. Only where accents are routinely left out.
        case respelling
    }
    package var word: String
    var score: Double
    var kind: Kind
    var cost = 0.0
    /// Which engine offered it, once answers from two languages are mixed.
    var language: Language?
}

struct Decision: Equatable {
    var word: String
    var changed: Bool
    var why: String
}

private enum Cost {
    static let nearKey = 2.2
    static let farKey = 6.0
    static let vowel = 3.5
    static let swap = 2.5
    static let missing = 3.0
    static let missingDouble = 1.8
    static let joiner = 0.3 // an apostrophe or hyphen left out
    static let extra = 3.5
    static let extraDouble = 2.0
    static let extraNear = 2.8
    static let firstLetter = 1.0
    static let max = 7.5
}
private let exactBonus = 4.0
private let completeBase = 1.0
private let completePerLetter = 0.35

private let swipePoints = 40
private let swipeReach = 1.7
private let swipeShape = 9.0
private let swipeEnds = 2.5

private let apostrophe = UInt16(39), hyphen = UInt16(45)

@inline(__always) private func isVowel(_ u: UInt16) -> Bool {
    u == 97 || u == 101 || u == 105 || u == 111 || u == 117
}
@inline(__always) private func isJoiner(_ u: UInt16) -> Bool { u == apostrophe || u == hyphen }

/// `swipePoints` points spread evenly along a polyline of x, y pairs, made one at a time, in order.
private struct Spread {
    let flat: UnsafePointer<Double>
    let count: Int
    let step: Double
    var seg = 1, walked = 0.0, segment: Double

    init(_ flat: UnsafePointer<Double>, _ count: Int, length: Double) {
        self.flat = flat
        self.count = length == 0 ? 1 : count
        step = length / Double(swipePoints - 1)
        segment = count > 1 ? ((flat[2] - flat[0]) * (flat[2] - flat[0]) + (flat[3] - flat[1]) * (flat[3] - flat[1])).squareRoot() : 0
    }

    mutating func point(_ k: Int) -> (x: Float, y: Float) {
        if count == 1 { return (Float(flat[0]), Float(flat[1])) }
        let target = Double(k) * step
        while seg < count - 1, walked + segment < target {
            walked += segment
            seg += 1
            let dx = flat[2 * seg] - flat[2 * seg - 2], dy = flat[2 * seg + 1] - flat[2 * seg - 1]
            segment = (dx * dx + dy * dy).squareRoot()
        }
        let f = segment > 0 ? min(1, (target - walked) / segment) : 0
        return (Float(flat[2 * seg - 2] + f * (flat[2 * seg] - flat[2 * seg - 2])), Float(flat[2 * seg - 1] + f * (flat[2 * seg + 1] - flat[2 * seg - 1])))
    }
}

/// Keeps the best few. Among equals, the first one pushed stays ahead.
private struct Best<Item> {
    let limit: Int
    private(set) var items: [(score: Double, item: Item)] = []

    init(_ limit: Int) { self.limit = limit }
    var floor: Double { items.count < limit ? -.infinity : items[items.count - 1].score }

    mutating func push(_ score: Double, _ item: @autoclosure () -> Item) {
        guard score > floor else { return }
        var i = items.count
        while i > 0, items[i - 1].score < score { i -= 1 }
        items.insert((score, item()), at: i)
        if items.count > limit { items.removeLast() }
    }
}

package final class Engine {
    let pack: LanguagePack
    let rules: LanguageRules
    private(set) var memory: Memory

    // The memory, by dictionary id. Words outside the dictionary get the ids after the last one.
    private var uses: [Int: Int] = [:]
    private var blocked: Set<Int> = []
    private var taught: [(word: String, spelling: Spelling)] = []

    private struct Elision { let word: String; let letters: [UInt16]; let id: Int }
    private let elisions: [Elision]
    private let elidedFirsts: [UInt16]

    private var centres: [(letter: UInt16, at: Point)] = []
    private var centreOf = [Point?](repeating: nil, count: 128)
    private let adjacent = UnsafeMutablePointer<Bool>.allocate(capacity: 128 * 128)
    private let grid = UnsafeMutablePointer<Float>.allocate(capacity: 48 * 52)
    private let corners = UnsafeMutablePointer<Double>.allocate(capacity: 2 * 256)

    package convenience init(pack: LanguagePack) { self.init(pack: pack, memory: Memory()) }

    init(pack: LanguagePack, memory: Memory) {
        self.pack = pack
        self.memory = memory
        rules = pack.language.rules
        elisions = pack.language.rules.elisions.compactMap { word in
            pack.id(of: word).map { Elision(word: word, letters: Array(word.utf16.dropLast()), id: $0) }
        }
        elidedFirsts = pack.language.rules.elidedFirsts.map { $0.utf16.first! }.sorted()
        adjacent.initialize(repeating: false, count: 128 * 128)
        grid.initialize(repeating: 0, count: 48 * 52)
        corners.initialize(repeating: 0, count: 2 * 256)
        indexMemory()
    }

    deinit {
        adjacent.deallocate()
        grid.deallocate()
        corners.deallocate()
    }

    private var foldsAccents: Bool { rules.accentSlip != nil }

    // MARK: vocabulary

    func update(_ change: (inout Memory) -> Void) {
        change(&memory)
        indexMemory()
    }

    private func indexMemory() {
        switch memory.takeChange() {
        case .everything:
            uses = [:]
            blocked = []
            taught = []
            for (word, _) in memory.words.sorted(by: { ($0.value.lastUsed, $0.key) < ($1.value.lastUsed, $1.key) }) { index(word) }
            for word in memory.blocked { index(word) }
        case .words(let words):
            for word in words { index(word) }
        }
    }

    private func index(_ word: String) {
        if let id = pack.id(of: word) {
            uses[id] = memory.words[word]?.uses
            if memory.isBlocked(word) { blocked.insert(id) } else { blocked.remove(id) }
            return
        }
        let place = taught.firstIndex { $0.word == word }
        if memory.knows(word) {
            if place == nil { taught.append((word, Spelling(word, foldingAccents: foldsAccents))) }
        } else if let place {
            taught.remove(at: place)
        }
    }

    private func word(_ id: Int) -> String { id < pack.count ? pack.word(id) : taught[id - pack.count].word }
    private func isBlocked(_ id: Int) -> Bool { id < pack.count ? blocked.contains(id) : memory.isBlocked(taught[id - pack.count].word) }

    func inDictionary(_ word: String) -> Bool { pack.id(of: word) != nil }
    func isKnown(_ word: String) -> Bool { inDictionary(word) || memory.knows(word) }

    /// How a lowercase word should be written: the person's own form first, then the dictionary's.
    func casedForm(_ word: String) -> String {
        if let form = knownForm(word) { return form }
        if let suffix = rules.possessive, word.hasSuffix(suffix), let form = knownForm(String(word.dropLast(suffix.count))) { return form + suffix }
        let (elision, rest) = splitElisions(word)
        if elision != nil, !rest.isEmpty { return word.dropLast(rest.count) + casedForm(rest) }
        return word
    }

    private func knownForm(_ word: String) -> String? { memory.form(word) ?? pack.id(of: word).flatMap(pack.casedForm) }

    /// "qu'il" is the elision "qu'" and the word "il". A word without one comes back whole.
    func splitElisions(_ word: String) -> (elision: String?, rest: String) {
        var rest = Substring(word), last: String?
        while let found = rules.elisions.first(where: { rest.count >= $0.count && normalise(String(rest.prefix($0.count))) == $0 }) {
            last = found
            rest = rest.dropFirst(found.count)
        }
        return (last, String(rest))
    }

    // MARK: language model

    package struct Context {
        var previous: Previous
        fileprivate var followers: [Int: Double]?
        fileprivate var order: [Int] = []
        fileprivate var own: [String: Memory.Entry] = [:]
        fileprivate var ownByID: [Int: Int] = [:]
        fileprivate var ownTotal = 0
    }

    package func context(_ previous: Previous) -> Context {
        var c = Context(previous: previous)
        var list: UnsafeBufferPointer<LanguagePack.Follower>?
        switch previous {
        case .sentenceStart: list = pack.starters
        case .word(let word):
            if let id = pack.id(of: word) { list = pack.followers(id) }
            c.own = memory.after(word)
            for (next, entry) in c.own {
                c.ownTotal += entry.uses
                if let id = pack.id(of: next) { c.ownByID[id] = entry.uses }
            }
        case .unknown: break
        }
        if let list, !list.isEmpty {
            c.order = list.map(\.id)
            c.followers = Dictionary(list.map { ($0.id, $0.probability) }) { $1 }
        }
        return c
    }

    /// ln P(word | context)
    private func logProbability(_ id: Int, _ c: Context) -> Double {
        if id < pack.count { return logProbability(unigram: pack.probability(id), follower: c.followers?[id], uses: uses[id], here: c.ownByID[id], c) }
        let word = taught[id - pack.count].word
        return logProbability(unigram: 1e-8, follower: nil, uses: memory.count(word), here: c.own[word]?.uses, c)
    }

    /// ln P(word | context) from the dictionary alone, so that what was just typed does not vouch for itself.
    /// A word it learned counts as a rare one. nil for a word it does not know.
    func dictionaryLogProbability(of word: String, _ c: Context) -> Double? {
        guard let id = pack.id(of: word) else { return memory.knows(word) ? log(1e-8) : nil }
        let unigram = pack.probability(id)
        return log(c.followers == nil ? unigram : 0.75 * (c.followers?[id] ?? 0) + 0.25 * unigram)
    }

    private func logProbability(unigram: Double, follower: Double?, uses: Int?, here: Int?, _ c: Context) -> Double {
        let general = c.followers == nil ? unigram : 0.75 * (follower ?? 0) + 0.25 * unigram
        let mine = Double(uses ?? 0) / Double(max(memory.total, 150))
        let mineHere = c.own.isEmpty ? mine : Double(here ?? 0) / Double(max(c.ownTotal, 4))
        return log(0.75 * general + 0.25 * (0.5 * mine + 0.5 * mineHere) + 1e-12)
    }

    /// The likeliest next words.
    func predict(_ c: Context, limit: Int = 3) -> [Candidate] {
        var best = Best<String>(limit)
        var seen: Set<String> = []
        func add(_ word: String, _ score: @autoclosure () -> Double) {
            guard !memory.isBlocked(word), word != c.previous.word, seen.insert(word).inserted else { return }
            best.push(score(), word)
        }
        for id in c.order { add(pack.word(id), logProbability(id, c)) }
        for (word, entry) in c.own.sorted(by: { ($1.value.uses, $1.value.lastUsed, $1.key) < ($0.value.uses, $0.value.lastUsed, $0.key) }) {
            add(word, pack.id(of: word).map { logProbability($0, c) }
                ?? logProbability(unigram: 1e-8, follower: nil, uses: memory.count(word), here: entry.uses, c))
        }
        for id in 0..<min(40, pack.count) { add(pack.word(id), logProbability(id, c)) }
        return best.items.map { Candidate(word: $0.item, score: $0.score, kind: .prediction) }
    }

    // MARK: layout

    /// Letter centres in key widths, top row first.
    package func setCentres(_ centres: [(letter: UInt16, at: Point)]) {
        self.centres = centres
        centreOf = Array(repeating: nil, count: 128)
        adjacent.update(repeating: false, count: 128 * 128)
        for a in centres {
            centreOf[Int(a.letter)] = a.at
            for b in centres where a.letter != b.letter && distance(a.at.x - b.at.x, a.at.y - b.at.y) < 1.5 {
                adjacent[Int(a.letter) * 128 + Int(b.letter)] = true
            }
        }
    }

    @inline(__always) private func near(_ a: UInt16, _ b: UInt16) -> Bool { a < 128 && b < 128 && adjacent[Int(a) * 128 + Int(b)] }
    @inline(__always) private func distance(_ x: Double, _ y: Double) -> Double { (x * x + y * y).squareRoot() }

    // MARK: tap correction

    private struct Fit {
        /// Cost if the typed letters were meant as the whole word.
        var whole: Double
        /// Cost if they are the beginning of it, and how many of its letters they cover.
        var start = Double.infinity
        var covered = 0
    }

    /// Weighted edit distance between what was typed and a word. nil once it is beyond saving.
    private func edit(_ t: SpellingView, _ w: SpellingView) -> Fit? {
        let m = t.count, n = w.count
        let cols = min(n, m + 3), width = cols + 1
        let accent = rules.accentSlip ?? 0
        let D = grid
        D[0] = 0
        var j = 1
        while j <= cols {
            D[j] = Float(Double(D[j - 1]) + missing(w, j - 1) + (j == 1 ? Cost.firstLetter : 0))
            j += 1
        }
        var i = 1
        while i <= m {
            let a = t.base[i - 1]
            let extra = extra(t, i - 1)
            let row = i * width, above = row - width
            var lowest = Double(D[above]) + extra + (i == 1 ? Cost.firstLetter : 0)
            D[row] = Float(lowest)
            j = 1
            while j <= cols {
                let b = w.base[j - 1]
                var v = Double(D[above + j - 1])
                if a != b {
                    v += (near(a, b) ? Cost.nearKey : isVowel(a) && isVowel(b) ? Cost.vowel : Cost.farKey) + (i == 1 && j == 1 ? Cost.firstLetter : 0)
                } else if t.marks[i - 1] != w.marks[j - 1] {
                    v += accent
                }
                v = min(v, Double(D[above + j]) + extra, Double(D[row + j - 1]) + missing(w, j - 1))
                if i > 1, j > 1, a != b, a == w.base[j - 2], t.base[i - 2] == b {
                    v = min(v, Double(D[above - width + j - 2]) + Cost.swap)
                }
                D[row + j] = Float(v)
                if v < lowest { lowest = v }
                j += 1
            }
            if lowest > Cost.max { return nil }
            i += 1
        }
        var fit = Fit(whole: n <= m + 3 ? Double(D[m * width + n]) : .infinity)
        j = max(1, m - 1)
        while j <= cols, j < n {
            let cost = Double(D[m * width + j])
            if cost < fit.start { fit.start = cost; fit.covered = j }
            j += 1
        }
        return fit
    }

    @inline(__always) private func missing(_ w: SpellingView, _ j: Int) -> Double {
        let ch = w.base[j]
        if isJoiner(ch) { return Cost.joiner }
        return j > 0 && w.base[j - 1] == ch ? Cost.missingDouble : Cost.missing
    }

    private func extra(_ t: SpellingView, _ i: Int) -> Double {
        let ch = t.base[i]
        if i > 0, t.base[i - 1] == ch { return Cost.extraDouble }
        if i > 0 && near(ch, t.base[i - 1]) || i + 1 < t.count && near(ch, t.base[i + 1]) { return Cost.extraNear }
        return Cost.extra
    }

    /// How many accents differ if `w` starts with the letters of `t`. nil if it does not.
    @inline(__always) private func accentSlips(_ t: SpellingView, startOf w: SpellingView) -> Int? {
        guard w.count >= t.count else { return nil }
        var slips = 0, i = 0
        while i < t.count {
            if t.base[i] != w.base[i] { return nil }
            if t.marks[i] != w.marks[i] { slips += 1 }
            i += 1
        }
        return slips
    }

    private func sameLetters(_ t: SpellingView, _ w: SpellingView) -> Bool {
        var i = 0, j = 0
        while j < w.count {
            if isJoiner(w.base[j]) { j += 1; continue }
            if i == t.count || t.base[i] != w.base[j] { return false }
            i += 1
            j += 1
        }
        return i == t.count
    }

    /// Candidates for the word being typed, best first.
    package func suggest(_ typed: String, _ c: Context, limit: Int = 6) -> [Candidate] {
        let spelling = Spelling(normalise(typed), foldingAccents: foldsAccents)
        let m = spelling.base.count
        guard m > 0, m <= 40 else { return [] }
        let dearest = min(Cost.max, 2.0 + 0.8 * Double(m)) // short words cannot absorb two slips
        struct Found { var id: Int; var joined: String?; var cost: Double; var kind: Candidate.Kind }
        var best = Best<Found>(limit)

        spelling.withView { t in
            func consider(_ id: Int, _ w: SpellingView) {
                let n = w.count
                if n < m - 2 { return }
                var cost = 0.0, left = 0
                var kind = Candidate.Kind.exact
                if let slips = accentSlips(t, startOf: w) {
                    cost = Double(slips) * (rules.accentSlip ?? 0)
                    left = n - m
                    kind = left > 0 ? .completion : slips > 0 ? .respelling : .exact
                } else {
                    guard m > 1, let fit = edit(t, w) else { return }
                    let asStart = m >= 3 && fit.start <= Cost.missing ? fit.start + completeBase + completePerLetter * Double(n - fit.covered) : .infinity
                    if fit.whole <= dearest, fit.whole <= asStart {
                        cost = fit.whole
                        kind = foldsAccents && sameLetters(t, w) ? .respelling : .correction
                    } else if asStart < .infinity {
                        cost = fit.start
                        left = n - fit.covered
                        kind = .completion
                    } else { return }
                }
                if isBlocked(id) { return }
                var score = logProbability(id, c) - cost
                if kind == .exact || kind == .respelling { score += exactBonus }
                if left > 0 { score -= completeBase + completePerLetter * Double(left) }
                best.push(score, Found(id: id, joined: nil, cost: cost, kind: kind))
            }

            var firsts = [t.base[0]]
            if m > 1 {
                if !firsts.contains(t.base[1]) { firsts.append(t.base[1]) } // swapped or missing first letter
                for (letter, _) in centres where near(t.base[0], letter) && !firsts.contains(letter) { firsts.append(letter) }
            }
            for first in firsts {
                for id in pack.ids(startingWith: first) { consider(Int(id), pack.spelling(Int(id))) }
            }
            for (i, own) in taught.enumerated() { own.spelling.withView { consider(pack.count + i, $0) } }
        }

        for e in elisions where spelling.base.starts(with: e.letters) {
            for (id, slips) in wordsAfter(e, in: spelling) {
                let joined = e.word + pack.word(id)
                if memory.isBlocked(joined) || isBlocked(id) { continue }
                let cost = Cost.joiner + Double(slips) * (rules.accentSlip ?? 0)
                let score = logProbability(e.id, c) + logProbability(id, context(.word(e.word))) - cost + exactBonus
                best.push(score, Found(id: id, joined: joined, cost: cost, kind: .respelling))
            }
        }
        return best.items.map { Candidate(word: $0.item.joined ?? word($0.item.id), score: $0.score, kind: $0.item.kind, cost: $0.item.cost) }
    }

    /// "jai" is j'ai with the apostrophe left out: the words that fit after the elision.
    /// A short remainder has to be a usual follower, or every abbreviation would look like one.
    private func wordsAfter(_ e: Elision, in typed: Spelling) -> [(id: Int, slips: Int)] {
        var rest = typed
        rest.base.removeFirst(e.letters.count)
        rest.marks.removeFirst(e.letters.count)
        guard let first = rest.base.first, elidedFirsts.contains(first) else { return [] }
        let usual = Set(pack.followers(e.id).map(\.id))
        return rest.withView { t in
            pack.ids(startingWith: first).compactMap { id in
                let w = pack.spelling(Int(id))
                guard w.count == t.count, t.count >= 4 || usual.contains(Int(id)), let slips = accentSlips(t, startOf: w) else { return nil }
                return (Int(id), slips)
            }
        }
    }

    /// How many candidates `decide` looks at.
    static let field = 8

    /// What should happen to a finished word when space is pressed.
    /// `candidates` are those of `suggest(typed, c, limit: Engine.field)`, for callers that have them already.
    func decide(_ typed: String, _ c: Context, _ mode: Settings.Autocorrect, candidates: [Candidate]? = nil) -> Decision {
        func keep(_ why: String) -> Decision { Decision(word: typed, changed: false, why: why) }
        let t = normalise(typed)
        let spelling = Spelling(t, foldingAccents: foldsAccents)
        let m = spelling.base.count
        if mode == .off { return keep("autocorrect is off") }
        if m < 2 { return keep("single letter") }
        if t.utf16.contains(where: { (48...57).contains($0) }) { return keep("has a digit") }
        if typed.dropFirst().contains(where: \.isUppercase), typed != typed.uppercased() { return keep("you chose the capitals") }
        if memory.knows(t) { return keep("in your memory") }
        if let fixed = rules.contractions[t], !memory.isBlocked(fixed) { return Decision(word: fixed, changed: true, why: "apostrophe") }

        let list = candidates ?? suggest(typed, c, limit: Self.field)
        if inDictionary(t) {
            // Assertive: replace a real word only when another is overwhelmingly likelier here.
            if mode == .assertive, let own = list.first(where: { $0.kind == .exact }), let rival = list.first(where: { $0.kind == .correction }),
               rival.cost <= Cost.swap, rival.score > own.score + 3 {
                return Decision(word: rival.word, changed: true, why: why(spelling, rival.word) + ", likelier here")
            }
            return keep("a real word")
        }

        if let same = list.first(where: { $0.kind == .respelling }) { return Decision(word: same.word, changed: true, why: why(spelling, same.word)) }

        let fixes = list.filter { $0.kind == .correction && !rules.elisions.contains($0.word) } // an elision is not a finished word
        guard let best = fixes.first else { return keep("no close word") }
        let second = fixes.dropFirst().first
        let why = why(spelling, best.word)
        if why == "apostrophe" { return Decision(word: best.word, changed: true, why: why) }
        let lead = second.map { best.score - $0.score } ?? .infinity
        let unsure = "could be \(best.word) or \(second?.word ?? "")"
        if mode == .assertive {
            if lead < 0.3 { return keep(unsure) }
        } else {
            // Short unknown tokens are usually abbreviations (ty, np, ofc): leave them unless the slip is obvious.
            if m <= 2 { return keep("too short to be sure") }
            let rare = pack.id(of: best.word).map { pack.probability($0) < 1e-4 } ?? false
            if m == 3, best.cost > Cost.swap || lead < 2.0 || rare { return keep("too short to be sure") }
            if best.cost > 4.6 { return keep("not sure enough") }
            if lead < 1.0 { return keep(unsure) }
        }
        return Decision(word: best.word, changed: true, why: why)
    }

    private func why(_ t: Spelling, _ word: String) -> String {
        let w = Spelling(word, foldingAccents: foldsAccents)
        if w.marks.filter({ $0 != apostrophe }) == t.marks { return "apostrophe" }
        if foldsAccents, w.base.filter({ !isJoiner($0) }) == t.base { return "accent" }
        if w.base.count == t.base.count { return w.base.sorted() == t.base.sorted() ? "swapped letters" : "nearby key" }
        return w.base.count > t.base.count ? "missing letter" : "extra letter"
    }

    // MARK: swipe decoding

    /// Spreads `swipePoints` points evenly along a polyline of x, y pairs.
    private func resample(_ flat: UnsafePointer<Double>, _ count: Int, length: Double, into out: UnsafeMutablePointer<Float>) {
        var spread = Spread(flat, count, length: length)
        for k in 0..<swipePoints { (out[2 * k], out[2 * k + 1]) = spread.point(k) }
    }

    private func length(_ flat: UnsafePointer<Double>, _ count: Int) -> Double {
        var total = 0.0, i = 1
        while i < count {
            total += distance(flat[2 * i] - flat[2 * i - 2], flat[2 * i + 1] - flat[2 * i - 1])
            i += 1
        }
        return total
    }

    /// Fills `corners` with the key centres a word runs through, after the letters of `lead`. nil if a letter has no key.
    @inline(__always) private func trace(_ w: SpellingView, after lead: [UInt16] = []) -> Int? {
        var count = 0, last = UInt16(0), i = 0
        while i < lead.count + w.count {
            let ch = i < lead.count ? lead[i] : w.base[i - lead.count]
            i += 1
            if !isSwipeLetter(ch) || ch == last { continue }
            guard let p = centreOf[Int(ch)] else { return nil }
            corners[2 * count] = p.x
            corners[2 * count + 1] = p.y
            count += 1
            last = ch
        }
        return count > 0 ? count : nil
    }

    @inline(__always) private func lastLetter(_ w: SpellingView) -> UInt16? {
        var i = w.count - 1
        while i >= 0, !isSwipeLetter(w.base[i]) { i -= 1 }
        return i >= 0 ? w.base[i] : nil
    }

    /// Points are in key widths, in the same space as the centres.
    package func decodeSwipe(_ points: [Point], _ c: Context, limit: Int = 6) -> [Candidate] {
        guard !points.isEmpty else { return [] }
        let flat = points.flatMap { [Double(Float($0.x)), Double(Float($0.y))] }
        let total = length(flat, points.count)
        if total < 0.5 { return [] }
        var gesture = [Float](repeating: 0, count: 2 * swipePoints)
        resample(flat, points.count, length: total, into: &gesture)

        let last = 2 * swipePoints - 2
        let from = Point(Double(gesture[0]), Double(gesture[1])), to = Point(Double(gesture[last]), Double(gesture[last + 1]))
        let starts = centres.filter { distance($0.at.x - from.x, $0.at.y - from.y) < swipeReach }.map(\.letter)
        let ends = centres.filter { distance($0.at.x - to.x, $0.at.y - to.y) < swipeReach }.map(\.letter)

        // A word after an elision (c'est, l'hôpital) is one candidate whose path runs through both.
        struct Swiped { var id: Int; var elision: Int? }
        var best = Best<Swiped>(limit)
        gesture.withUnsafeBufferPointer { buffer in
            let g = buffer.baseAddress!
            func consider(_ id: Int, _ w: SpellingView, after pair: (elision: Int, model: Double)? = nil) {
                guard let count = trace(w, after: pair.map { elisions[$0.elision].letters } ?? []) else { return }
                let ideal = length(corners, count)
                // People cut corners, so a gesture is usually a little shorter than the ideal path.
                if total < 0.5 * ideal - 1.0 || total > 1.4 * ideal + 1.6 || isBlocked(id) { return }
                let model = pair?.model ?? logProbability(id, c)
                // The path's points are made as they are compared, so a poor match stops early.
                var spread = Spread(corners, count, length: ideal), end = spread
                func gap(_ i: Int, _ p: (x: Float, y: Float)) -> Double {
                    let dx = Double(g[i]) - Double(p.x), dy = Double(g[i + 1]) - Double(p.y)
                    return dx * dx + dy * dy
                }
                let offEnds = swipeEnds * (gap(0, spread.point(0)) + gap(last, end.point(swipePoints - 1)))
                let budget = (model - offEnds - best.floor) * Double(swipePoints) / swipeShape // stop summing once it cannot make the list
                if budget <= 0 { return }
                var sum = 0.0, k = 0
                while k < swipePoints {
                    sum += gap(2 * k, spread.point(k))
                    if sum > budget { return }
                    k += 1
                }
                if let e = pair?.elision, memory.isBlocked(elisions[e].word + word(id)) { return }
                best.push(model - swipeShape * sum / Double(swipePoints) - offEnds, Swiped(id: id, elision: pair?.elision))
            }
            for s in starts {
                for e in ends {
                    for id in pack.ids(from: s, to: e) { consider(Int(id), pack.spelling(Int(id))) }
                }
            }
            let taughtPaths = taught.map { own in
                var path = own.spelling
                path.base = Spelling(own.word, foldingAccents: true).letters
                path.marks = path.base
                return path
            }
            for (i, path) in taughtPaths.enumerated() {
                guard path.base.count >= 2, starts.contains(path.base[0]), ends.contains(path.base[path.base.count - 1]) else { continue }
                path.withView { consider(pack.count + i, $0) }
            }

            if let previous = c.previous.word, rules.elisions.contains(previous) { return }
            for (index, e) in elisions.enumerated() where starts.contains(e.letters[0]) {
                let after = context(.word(e.word))
                let lead = logProbability(e.id, c)
                func considerAfter(_ id: Int, _ w: SpellingView) {
                    guard w.count > 0, elidedFirsts.contains(w.base[0]), let last = lastLetter(w), ends.contains(last) else { return }
                    consider(id, w, after: (index, lead + logProbability(id, after)))
                }
                var usual = Set(pack.followers(e.id).map(\.id))
                usual.formUnion(after.ownByID.keys)
                for id in usual.sorted() { considerAfter(id, pack.spelling(id)) }
                for (i, path) in taughtPaths.enumerated() { path.withView { considerAfter(pack.count + i, $0) } }
                // The rest by frequency, down to where the back-off alone cannot make the list.
                // A path starts and ends on its first and last letters, so missing them has a known cost.
                let start = centreOf[Int(e.letters[0])]!
                for end in ends {
                    let finish = centreOf[Int(end)]!
                    let a = start.x - from.x, b = start.y - from.y, y = finish.x - to.x, z = finish.y - to.y
                    let gaps = a * a + b * b + y * y + z * z
                    let edges = (swipeEnds + swipeShape / Double(swipePoints)) * gaps - 1e-3
                    if lead - edges <= best.floor { continue }
                    for first in elidedFirsts {
                        for id in pack.ids(from: first, to: end) where !usual.contains(Int(id)) {
                            let id = Int(id), used = uses.isEmpty ? nil : uses[id]
                            let model = lead + logProbability(unigram: pack.probability(id), follower: nil, uses: used, here: nil, after)
                            if model - edges <= best.floor {
                                if used == nil { break }
                                continue
                            }
                            consider(id, pack.spelling(id), after: (index, model))
                        }
                    }
                }
            }
        }
        return best.items.map { Candidate(word: ($0.item.elision.map { elisions[$0].word } ?? "") + word($0.item.id), score: $0.score, kind: .swipe) }
    }
}
