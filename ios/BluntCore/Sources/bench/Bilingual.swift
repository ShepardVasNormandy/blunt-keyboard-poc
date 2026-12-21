// en+fr against EN and FR on real sentences: English, French, and sentences that switch language.
// Every word is typed through a TypingSession three ways: with one slip and no accents, exactly as
// written, and as a machine-made swipe. QWERTY in every mode, learning off, careful autocorrect.
//
//   swift run -c release bench en+fr bilingual <english.txt> <french.tsv> [sentences per set]
//
// MODES=en+fr runs only the modes named. english.txt is plain prose, split at . ! ? and line ends. french.tsv is the Tatoeba export (id, lang, text).
import BluntCore
import Foundation

private func plain(_ s: String) -> String {
    s.lowercased().precomposedStringWithCanonicalMapping.replacingOccurrences(of: "\u{2019}", with: "'")
}

private func unaccented(_ s: String) -> String {
    s.replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "Œ", with: "Oe")
        .replacingOccurrences(of: "æ", with: "ae").folding(options: .diacriticInsensitive, locale: nil)
}

/// Sentences of 4 to 16 plain words: letters, inner apostrophes and hyphens, no digits or code.
private func sentences(_ text: String) -> [[String]] {
    let marks = CharacterSet(charactersIn: ",;:\"\u{ab}\u{bb}\u{201c}\u{201d}()")
    return text.replacingOccurrences(of: "\u{2019}", with: "'")
        .components(separatedBy: CharacterSet(charactersIn: ".!?\n\u{2026}")).compactMap { line in
            let words = line.split(whereSeparator: \.isWhitespace).map { String($0).trimmingCharacters(in: marks) }.filter { !$0.isEmpty }
            guard (4...16).contains(words.count) else { return nil }
            for w in words {
                guard w.first!.isLetter, w.last!.isLetter, w.allSatisfy({ $0.isLetter || $0 == "'" || $0 == "-" }) else { return nil }
                if w.dropFirst().contains(where: \.isUppercase) { return nil }
            }
            return words
        }
}

private final class Host {
    var before = ""
    func apply(_ edits: [Edit]) {
        for edit in edits {
            switch edit {
            case .delete(let n): before.removeLast(min(n, before.count))
            case .insert(let s): before += s
            case .moveCaret: break
            }
        }
    }
}

private final class Desk: Store {
    var files: [String: Data] = [:]
    func read(_ key: String) -> Data? { files[key] }
    func write(_ data: Data, _ key: String) throws { files[key] = data }
}

private final class Typist {
    let session: TypingSession
    let host = Host()
    private final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }
    private let clock = Clock()

    init(_ mode: Mode) {
        var settings = Settings()
        settings.mode = mode
        settings.layouts[mode] = .qwerty
        settings.learn = false
        let desk = Desk()
        desk.files["settings"] = try! JSONEncoder().encode(settings)
        let clock = clock
        session = TypingSession(store: desk, clock: { clock.now })
    }

    func send(_ event: TypingSession.Event) {
        host.apply(session.handle(event).edits)
        clock.now += 0.12
    }

    func become(_ text: String) {
        clock.now += 1
        host.before = text
        send(.hostText(HostText(before: text)))
    }

    func type(_ word: String) {
        for ch in word {
            send(.character(session.view.shift == .off || ch.isUppercase ? ch : Character(ch.uppercased())))
        }
    }

    var bar: [String] { session.view.slots.compactMap { $0.map { plain($0.label) } } }

    /// The last word in the field.
    var lastWord: String { plain(String(host.before.split(whereSeparator: \.isWhitespace).last ?? "")) }
}

/// One slip a thumb makes: a neighbouring key, two letters swapped, one left out or one doubled.
private func slip(_ word: String, _ near: [Character: [Character]], _ r: inout Random) -> String {
    var letters = Array(word)
    let i = Int(r.next() * Double(letters.count))
    switch Int(r.next() * 4) {
    case 0:
        let lower = Character(letters[i].lowercased())
        if let options = near[lower], !options.isEmpty {
            let pick = options[Int(r.next() * Double(options.count))]
            letters[i] = letters[i].isUppercase ? Character(pick.uppercased()) : pick
        } else { letters.remove(at: i) }
    case 1 where i + 1 < letters.count && letters[i] != letters[i + 1]: letters.swapAt(i, i + 1)
    case 2 where i > 0: letters.remove(at: i)
    default: letters.insert(letters[i], at: i)
    }
    return String(letters)
}

private struct Tally {
    var slipped = 0, fixed = 0, slipInBar = 0
    var words = 0, predicted = 0, changed = 0, validChanged = 0
    var swiped = 0, swipeRight = 0
    var changedExamples: [String] = []
}

func bilingual(englishPath: String, frenchPath: String, count: Int) throws {
    var r = Random(7)
    func sample(_ all: [[String]]) -> [[String]] {
        var pool = all, out: [[String]] = []
        while out.count < count, !pool.isEmpty { out.append(pool.remove(at: Int(r.next() * Double(pool.count)))) }
        return out
    }
    let english = sample(sentences(try String(contentsOfFile: englishPath, encoding: .utf8)))
    let frenchText = try String(contentsOfFile: frenchPath, encoding: .utf8).split(separator: "\n").prefix(200_000)
        .compactMap { $0.split(separator: "\t", maxSplits: 2).last.map(String.init) }.joined(separator: "\n")
    let french = sample(sentences(frenchText))

    // A switch half way: the start of one sentence and the end of another, in turn English first and French first.
    let mixed = zip(english, french).enumerated().map { i, pair in
        let (a, b) = i % 2 == 0 ? pair : (pair.1, pair.0)
        return Array(a.prefix(a.count / 2 + 1)) + Array(b.suffix(b.count - b.count / 2))
    }
    let sets: [(String, [[String]])] = [("English", english), ("French", french), ("Mixed", mixed)]

    let enPack = try LanguagePack.bundled(.en), frPack = try LanguagePack.bundled(.fr)
    func valid(_ w: String) -> Bool { enPack.id(of: w) != nil || frPack.id(of: w) != nil }

    let centres = Layout.of(.qwerty).idealCentres()
    var near: [Character: [Character]] = [:]
    for (a, p) in centres where a.isLetter {
        near[a] = centres.filter { $0.key != a && $0.key.isLetter && hypot($0.value.x - p.x, $0.value.y - p.y) < 1.5 }.map(\.key).sorted()
    }

    print("Bilingual benchmark, QWERTY, careful autocorrect, learning off, \(count) sentences per set")
    print("  english: \(englishPath)\n  french: \(frenchPath)")
    var swipeTimes: [Double] = []
    for (name, set) in sets {
        for mode in [Mode.en, .fr, .bilingual] where ProcessInfo.processInfo.environment["MODES"].map({ $0.split(separator: ",").contains(Substring(mode.rawValue)) }) ?? true {
            let t = Typist(mode)
            var tally = Tally()
            var r = Random(11)
            for words in set {
                for (i, word) in words.enumerated() {
                    let prefix = words.prefix(i).joined(separator: " ") + (i > 0 ? " " : "")
                    let target = plain(word)

                    t.become(prefix)
                    tally.words += 1
                    if t.bar.contains(target) { tally.predicted += 1 }
                    t.type(word)
                    t.send(.space)
                    if t.lastWord != target {
                        tally.changed += 1
                        if valid(target) {
                            tally.validChanged += 1
                            if tally.changedExamples.count < 8 { tally.changedExamples.append("\(word)>\(t.lastWord)") }
                        }
                    }

                    let bare = unaccented(word)
                    if bare.count >= 3 {
                        t.become(prefix)
                        t.type(slip(bare, near, &r))
                        tally.slipped += 1
                        if t.bar.contains(target) { tally.slipInBar += 1 }
                        t.send(.space)
                        if t.lastWord == target { tally.fixed += 1 }
                    }

                    let path = swipeLetters(word)
                    if Set(path).count >= 2, let points = synthSwipe(path, centres, &r, aim: 0.3) {
                        t.become(prefix)
                        let time = milliseconds { t.send(.swipe(points)) }
                        if mode == .bilingual { swipeTimes.append(time) }
                        tally.swiped += 1
                        if t.lastWord == target { tally.swipeRight += 1 }
                    }
                }
            }
            func pct(_ a: Int, _ b: Int) -> String { String(format: "%5.1f%%", 100 * Double(a) / Double(max(b, 1))) }
            print(String(format: "  %-8@ %-6@ slip fixed %@  slip in bar %@  swipe top-1 %@  predicted in bar %@  exact changed %d of %d, valid %d  %@",
                         name, mode.short, pct(tally.fixed, tally.slipped), pct(tally.slipInBar, tally.slipped),
                         pct(tally.swipeRight, tally.swiped), pct(tally.predicted, tally.words),
                         tally.changed, tally.words, tally.validChanged, tally.changedExamples.joined(separator: " ")))
        }
    }
    if !swipeTimes.isEmpty { report("en+fr swipe, decoding in both and inserting", swipeTimes) }
}
