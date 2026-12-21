/// What the keyboard writes in: one language, or English and French together.
public enum Mode: String, Codable, CaseIterable, Sendable {
    case en, fr
    case bilingual = "en+fr"

    public init(_ language: Language) {
        switch language {
        case .en: self = .en
        case .fr: self = .fr
        }
    }

    public var languages: [Language] {
        switch self {
        case .en: [.en]
        case .fr: [.fr]
        case .bilingual: [.en, .fr]
        }
    }

    public var name: String { languages.map(\.name).joined(separator: " \u{b7} ") }

    /// What the language key shows.
    public var short: String { rawValue.uppercased() }

    public var defaultLayout: Layout.ID { self == .bilingual ? .qwerty : languages[0].defaultLayout }

    /// The language key goes round EN, FR, EN+FR.
    public var next: Mode {
        switch self {
        case .en: .fr
        case .fr: .bilingual
        case .bilingual: .en
        }
    }
}
