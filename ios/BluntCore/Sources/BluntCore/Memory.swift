import Foundation

/// Everything the keyboard learns about one person in one language.
/// Saved in the web prototype's shape: words { word: {c, t, f?, k?} }, pairs { "prev next": {c, t} }, blocked { word: 1 }.
struct Memory: Equatable {
    struct Entry: Equatable {
        var uses = 0
        var lastUsed: Date
        /// How this person writes the word, when it is not plain lowercase.
        var form: String?
        /// Added or restored on purpose.
        var kept = false
    }

    enum Change: Equatable { case words(Set<String>), everything }

    private(set) var words: [String: Entry] = [:]
    private(set) var pairs: [String: [String: Entry]] = [:]
    private(set) var blocked: Set<String> = []
    private(set) var total = 0
    private var unread = Change.everything

    init() {}

    /// What changed since the last call.
    mutating func takeChange() -> Change {
        defer { unread = .words([]) }
        return unread
    }

    private mutating func touch(_ word: String) {
        if case .words(let others) = unread { unread = .words(others.union([word])) }
    }

    // MARK: reading

    func count(_ word: String) -> Int { words[word]?.uses ?? 0 }
    func form(_ word: String) -> String? { words[word]?.form }
    func isBlocked(_ word: String) -> Bool { blocked.contains(word) }
    func after(_ word: String) -> [String: Entry] { pairs[word] ?? [:] }

    /// A word outside the dictionary counts as known once it was kept on purpose or used twice.
    func knows(_ word: String) -> Bool { words[word].map { $0.kept || $0.uses >= 2 } ?? false }

    // MARK: learning

    mutating func seen(_ word: String, after previous: String?, form: String? = nil, at now: Date) {
        var entry = words[word] ?? Entry(lastUsed: now)
        entry.uses += 1
        entry.lastUsed = now
        if let form, form != word { entry.form = form }
        words[word] = entry
        total += 1
        if let previous {
            var pair = pairs[previous]?[word] ?? Entry(lastUsed: now)
            pair.uses += 1
            pair.lastUsed = now
            pairs[previous, default: [:]][word] = pair
        }
        touch(word)
    }

    /// Takes back one `seen`, for a word that was deleted or replaced straight away.
    mutating func unsee(_ word: String, after previous: String?) {
        if var entry = words[word], entry.uses > 0 {
            entry.uses -= 1
            total -= 1
            words[word] = entry.uses == 0 && !entry.kept ? nil : entry
        }
        if let previous, var pair = pairs[previous]?[word] {
            pair.uses -= 1
            pairs[previous]?[word] = pair.uses > 0 ? pair : nil
            if pairs[previous]?.isEmpty == true { pairs[previous] = nil }
        }
        touch(word)
    }

    mutating func keep(_ word: String, form: String? = nil, at now: Date) {
        var entry = words[word] ?? Entry(lastUsed: now)
        if entry.uses == 0 {
            entry.uses = 1
            total += 1
        }
        entry.kept = true
        if let form { entry.form = form } // may equal the word: "keep paris lowercase" is a choice too
        words[word] = entry
        blocked.remove(word)
        touch(word)
    }

    mutating func forget(_ word: String) {
        if let entry = words.removeValue(forKey: word) { total -= entry.uses }
        pairs[word] = nil
        for (previous, next) in pairs where next[word] != nil {
            pairs[previous]![word] = nil
            if pairs[previous]!.isEmpty { pairs[previous] = nil }
        }
        touch(word)
    }

    mutating func forgetPair(_ previous: String, _ word: String) {
        pairs[previous]?[word] = nil
        if pairs[previous]?.isEmpty == true { pairs[previous] = nil }
    }

    mutating func block(_ word: String) { blocked.insert(word); touch(word) }
    mutating func unblock(_ word: String) { blocked.remove(word); touch(word) }
}

extension Memory: Codable {
    private enum Keys: String, CodingKey { case v, words, pairs, blocked }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        for (word, entry) in try c.decodeIfPresent([String: Entry].self, forKey: .words) ?? [:] where entry.uses > 0 || entry.kept {
            words[word] = entry
            total += entry.uses
        }
        for (key, entry) in try c.decodeIfPresent([String: Entry].self, forKey: .pairs) ?? [:] where entry.uses > 0 {
            let parts = key.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2 { pairs[parts[0], default: [:]][parts[1]] = entry }
        }
        blocked = Set((try c.decodeIfPresent([String: Int].self, forKey: .blocked) ?? [:]).keys)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(1, forKey: .v)
        try c.encode(words, forKey: .words)
        var flat: [String: Entry] = [:]
        for (previous, next) in pairs { for (word, entry) in next { flat["\(previous) \(word)"] = entry } }
        try c.encode(flat, forKey: .pairs)
        try c.encode(Dictionary(uniqueKeysWithValues: blocked.map { ($0, 1) }), forKey: .blocked)
    }
}

extension Memory.Entry: Codable {
    private enum Keys: String, CodingKey { case c, t, f, k }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        uses = try c.decode(Int.self, forKey: .c)
        lastUsed = Date(timeIntervalSince1970: (try c.decodeIfPresent(Double.self, forKey: .t) ?? 0) / 1000)
        form = try c.decodeIfPresent(String.self, forKey: .f)
        kept = try c.decodeIfPresent(Int.self, forKey: .k) == 1
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(uses, forKey: .c)
        try c.encode((lastUsed.timeIntervalSince1970 * 1000).rounded(), forKey: .t)
        try c.encodeIfPresent(form, forKey: .f)
        if kept { try c.encode(1, forKey: .k) }
    }
}
