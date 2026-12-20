/// What the shell draws.
public struct ViewState: Equatable, Sendable {
    public enum Shift: Sendable { case off, once, lock }
    public enum Layer: Sendable { case letters, numbers, symbols }

    public struct Slot: Equatable, Sendable {
        public var label: String
        /// What `block` and `forget` take when the suggestion is held. nil: nothing to block.
        public var word: String?
        /// Space would insert this one.
        public var isPrimary = false
        /// A preview during a swipe: not tappable.
        public var isGhost = false
    }

    public var shift = Shift.off
    public var layer = Layer.letters
    public var slots: [Slot?] = [nil, nil, nil]
    public var status = ""
    public var canUndo = false
}

/// What the host's text field asks for.
public struct HostTraits: Equatable, Sendable {
    public enum Kind: Sendable { case text, email, url, number }

    public var autocap: Bool
    public var autocorrect: Bool
    public var kind: Kind

    public init(autocap: Bool = true, autocorrect: Bool = true, kind: Kind = .text) {
        self.autocap = autocap
        self.autocorrect = autocorrect
        self.kind = kind
    }
}

/// The active language's memory, sorted for display.
public struct MemorySummary: Equatable, Sendable {
    public struct Word: Equatable, Sendable {
        public let word, written: String
        public let uses: Int
        /// false: seen once, not suggested yet.
        public let isKnown: Bool
    }
    public struct Pair: Equatable, Sendable {
        public let previous, word: String
        public let uses: Int
    }
    public struct Shortcut: Equatable, Sendable {
        public let key, expansion: String
    }

    /// Words outside the dictionary, latest first.
    public let learned: [Word]
    /// Dictionary words, most used first. At most 40.
    public let usage: [Word]
    /// Most used first. At most 100.
    public let pairs: [Pair]
    public let pairCount: Int
    public let blocked: [String]
    public let shortcuts: [Shortcut]

    init(_ memory: Memory, shortcuts: [String: String], inDictionary: (String) -> Bool) {
        func row(_ word: String, _ entry: Memory.Entry) -> Word {
            Word(word: word, written: entry.form ?? word, uses: entry.uses, isKnown: memory.knows(word))
        }
        let words = memory.words.sorted { $0.key < $1.key }
        learned = words.filter { !inDictionary($0.key) }.sorted { $0.value.lastUsed > $1.value.lastUsed }.map(row)
        usage = words.filter { inDictionary($0.key) }.sorted { $0.value.uses > $1.value.uses }.prefix(40).map(row)
        let pairs = memory.pairs.flatMap { previous, next in next.map { (previous, $0.key, $0.value) } }
        pairCount = pairs.count
        self.pairs = pairs.sorted { ($1.2.uses, $1.2.lastUsed, $0.0, $0.1) < ($0.2.uses, $0.2.lastUsed, $1.0, $1.1) }
            .prefix(100).map { Pair(previous: $0.0, word: $0.1, uses: $0.2.uses) }
        blocked = memory.blocked.sorted()
        self.shortcuts = shortcuts.sorted { $0.key < $1.key }.map { Shortcut(key: $0.key, expansion: $0.value) }
    }
}
