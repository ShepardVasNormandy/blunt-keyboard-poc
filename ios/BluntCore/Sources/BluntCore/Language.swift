public enum Language: String, Codable, CaseIterable, Sendable {
    case en, fr

    public var name: String { rules.name }
    public var defaultLayout: Layout.ID { rules.defaultLayout }
}

struct LanguageRules: Sendable {
    var name: String
    var defaultLayout: Layout.ID
    /// Real words that nearly always mean the contraction.
    var contractions: [String: String] = [:]
    /// "'s" follows the capitals of its noun.
    var possessive: String?
    /// A word that is written with a capital whatever the settings say, alone or before an apostrophe.
    var alwaysCapital: String?
    /// Tokens ending in an apostrophe that stand on their own and give context to what follows.
    var elisions: [String] = []
    /// The first letters, without accents, of a word that can follow an elision.
    var elidedFirsts: Set<Character> = []
    /// Cost in nats of a missing or wrong accent. nil: an accented letter is a letter like any other.
    var accentSlip: Double?
    /// Marks that keep the space before them.
    var spacedMarks: Set<Character> = []
    var closingMarks: Set<Character> = ["\"", "'", "\u{201d}", "\u{2019}", ")", "]"]
}

extension Language {
    var rules: LanguageRules {
        switch self {
        case .en: Self.english
        case .fr: Self.french
        }
    }

    private static let english = LanguageRules(
        name: "English",
        defaultLayout: .qwerty,
        contractions: ["cant": "can't", "wont": "won't", "im": "i'm", "ive": "i've"],
        possessive: "'s",
        alwaysCapital: "i"
    )

    private static let french = LanguageRules(
        name: "Fran\u{e7}ais",
        defaultLayout: .azerty,
        elisions: ["l'", "d'", "j'", "qu'", "c'", "n'", "s'", "m'", "t'", "jusqu'", "lorsqu'", "puisqu'", "quoiqu'"],
        elidedFirsts: ["a", "e", "i", "o", "u", "y", "h"],
        accentSlip: 0.3,
        spacedMarks: ["?", "!", ":", ";"],
        closingMarks: ["\"", "'", "\u{201d}", "\u{2019}", ")", "]", "\u{bb}"]
    )
}
