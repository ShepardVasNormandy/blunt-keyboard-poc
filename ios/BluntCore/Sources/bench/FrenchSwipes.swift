// Synthetic French swipes on AZERTY, in the style of tools/eval.mjs: machine-made gestures for
// elided pairs (c'est, l'homme) and for ordinary words, both drawn by frequency from the pack.
// A pair draws its elision by frequency, then the word after it: either one of the elision's stored
// followers, by their frequency after it, or, after l' and d', which come before any noun, another
// word that can follow an elision, by its own frequency. That second kind leaves out the 300
// commonest words, function words that the stored followers already account for (l'et, d'il).
//
//   swift run -c release bench fr synthetic [trials]
import BluntCore
import Foundation

struct Random {
    private var seed: UInt32
    init(_ seed: UInt32) { self.seed = seed }

    /// mulberry32, as in tools/eval.mjs
    mutating func next() -> Double {
        seed = seed &+ 0x6d2b79f5
        var t = (seed ^ (seed >> 15)) &* (1 | seed)
        t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
        return Double(t ^ (t >> 14)) / 4294967296
    }

    mutating func gauss() -> Double { (-2 * log(1 - next())).squareRoot() * cos(2 * Double.pi * next()) }
}

/// Picks indices in proportion to their weights.
struct Draw {
    private var cumulative: [Double] = []
    let items: [Int]

    init(_ weighted: [(item: Int, weight: Double)]) {
        items = weighted.map(\.item)
        var total = 0.0
        cumulative = weighted.map { total += $0.weight; return total }
    }

    var total: Double { cumulative.last ?? 0 }

    func pick(_ r: inout Random) -> Int {
        let x = r.next() * total
        var low = 0, high = cumulative.count - 1
        while low < high {
            let mid = (low + high) / 2
            if cumulative[mid] < x { low = mid + 1 } else { high = mid }
        }
        return items[low]
    }
}

func swipeLetters(_ word: String) -> [Character] {
    let plain = word.replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae")
        .folding(options: .diacriticInsensitive, locale: nil)
    return plain.filter { ("a"..."z").contains($0) }
}

/// A gesture for these letters: noisy aim points, dense polyline, smoothed twice, jittered.
func synthSwipe(_ letters: [Character], _ centres: [Character: Point], _ r: inout Random, aim: Double) -> [Point]? {
    var aims: [Point] = []
    var last: Character?
    for ch in letters where ch != last {
        let c = centres[ch]!
        aims.append(Point(c.x + r.gauss() * aim, c.y + r.gauss() * aim))
        last = ch
    }
    guard aims.count >= 2 else { return nil }
    var dense: [Point] = []
    for (a, b) in zip(aims, aims.dropFirst()) {
        let steps = max(1, Int((hypot(b.x - a.x, b.y - a.y) / 0.08).rounded()))
        for s in 0..<steps { dense.append(Point(a.x + (b.x - a.x) * Double(s) / Double(steps), a.y + (b.y - a.y) * Double(s) / Double(steps))) }
    }
    dense.append(aims[aims.count - 1])
    for _ in 0..<2 {
        let h = 4
        dense = dense.indices.map { i in
            let window = dense[max(0, i - h)...min(dense.count - 1, i + h)]
            return Point(window.map(\.x).reduce(0, +) / Double(window.count), window.map(\.y).reduce(0, +) / Double(window.count))
        }
    }
    return dense.map { Point($0.x + r.gauss() * 0.02, $0.y + r.gauss() * 0.02) }
}

func frenchSwipes(trials: Int) throws {
    let pack = try LanguagePack.bundled(.fr)
    let layout = Layout.of(.azerty)
    let centres = layout.idealCentres()
    let engine = Engine(pack: pack)
    engine.setCentres(layout.rows.joined().compactMap { ch in centres[ch].map { (ch.utf16.first!, $0) } })
    let context = engine.context(.unknown)

    let words = (0..<pack.count).map(pack.word)
    let letters = words.map(swipeLetters)
    let isElision = words.map { $0.hasSuffix("'") }
    let canFollow = letters.map { $0.first.map("aeiouyh".contains) ?? false }

    let ordinary = Draw((0..<pack.count).filter { !isElision[$0] && letters[$0].count >= 2 }.map { ($0, pack.probability($0)) })
    let elisions = Draw((0..<pack.count).filter { isElision[$0] }.map { ($0, pack.probability($0)) })
    let beforeNouns = Draw(elisions.items.filter { ["l'", "d'"].contains(words[$0]) }.map { ($0, pack.probability($0)) })
    var after: [Int: (followers: Draw, others: Draw)] = [:]
    for e in elisions.items {
        let followers = Array(pack.followers(e))
        let usual = Set(followers.map(\.id))
        after[e] = (Draw(followers.map { ($0.id, $0.probability) }),
                    Draw((300..<pack.count).filter { canFollow[$0] && !usual.contains($0) }.map { ($0, pack.probability($0)) }))
    }

    func draw(_ kind: String, _ r: inout Random) -> (text: String, letters: [Character]) {
        if kind == "ordinary words" {
            let id = ordinary.pick(&r)
            return (words[id], letters[id])
        }
        let followers = kind == "pairs, stored followers"
        let e = (followers ? elisions : beforeNouns).pick(&r)
        let w = followers ? after[e]!.followers.pick(&r) : after[e]!.others.pick(&r)
        return (words[e] + words[w], letters[e] + letters[w])
    }

    print("Synthetic swipes, French, AZERTY, \(trials) of each kind drawn by frequency, no context")
    var times: [String: [Double]] = [:]
    for aim in [0.2, 0.3, 0.4] {
        for kind in ["pairs, stored followers", "pairs, other nouns", "ordinary words"] {
            var r = Random(42)
            var top1 = 0, top3 = 0, n = 0
            var misses: [String] = []
            for _ in 0..<trials {
                let (text, path) = draw(kind, &r)
                guard let points = synthSwipe(path, centres, &r, aim: aim) else { continue }
                var found: [String] = []
                times[kind, default: []].append(milliseconds { found = engine.decodeSwipe(points, context).map(\.word) })
                n += 1
                if found.first == text { top1 += 1 } else if misses.count < 12 { misses.append("\(text)>\(found.first ?? "-")") }
                if found.prefix(3).contains(text) { top3 += 1 }
            }
            print(String(format: "  aim %.1f  %-24@ top-1 %.1f%%  top-3 %.1f%%  (%d)  misses: %@",
                         aim, kind, 100 * Double(top1) / Double(n), 100 * Double(top3) / Double(n), n, misses.joined(separator: " ")))
        }
    }
    for (kind, list) in times.sorted(by: { $0.key < $1.key }) { report("decodeSwipe, \(kind)", list) }
    report("decodeSwipe, all", times.values.flatMap { $0 })
}
