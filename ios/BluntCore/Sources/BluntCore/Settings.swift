public struct Settings: Equatable, Sendable {
    public enum Autocorrect: String, Codable, CaseIterable, Sendable {
        case off, careful, assertive

        public var hint: String {
            switch self {
            case .off: "Nothing is changed. Suggestions still appear above the keys."
            case .careful: "Fixes a word only when it is not a word, the fix is one small slip away, and there is one clear candidate. Real words and short abbreviations are left alone."
            case .assertive: "Also fixes two-slip typos, and swaps a real word for a much likelier one (form, from)."
            }
        }
    }
    public enum Legend: String, Codable, CaseIterable, Sendable { case system, rounded, mono }
    public enum Trail: String, Codable, CaseIterable, Sendable { case off, plain, rainbow, sparkly }

    public var language = Language.en
    public var layouts: [Language: Layout.ID] = [:]
    public var colourway = "stock"
    /// "#rrggbb", or empty for the colourway's own.
    public var accent = ""
    public var keyHeight = 44.0
    public var legend = Legend.system
    public var numberRow = false
    public var punctKeys = true
    public var popups = true
    public var swipe = true
    public var trail = Trail.plain
    public var autocorrect = Autocorrect.careful
    public var autoCap = true
    public var properNouns = true
    public var doubleSpace = true
    public var learn = true

    public init() {}

    public var layout: Layout { Layout.of(layouts[language] ?? language.defaultLayout) }
}

extension Settings: Codable {
    private enum Keys: String, CodingKey {
        case language, layouts, colourway, accent, keyHeight, legend, numberRow, punctKeys, popups, swipe, trail
        case autocorrect, autoCap, properNouns, doubleSpace, learn
    }

    /// Anything missing or no longer understood falls back to its default.
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: Keys.self)
        func read<T: Decodable>(_ key: Keys, _ value: inout T) {
            if let saved = try? c.decode(T.self, forKey: key) { value = saved }
        }
        var named: [String: String] = [:]
        read(.layouts, &named)
        for (language, layout) in named {
            if let language = Language(rawValue: language), let layout = Layout.ID(rawValue: layout) { layouts[language] = layout }
        }
        read(.language, &language)
        read(.colourway, &colourway)
        read(.accent, &accent)
        read(.keyHeight, &keyHeight)
        read(.legend, &legend)
        read(.numberRow, &numberRow)
        read(.punctKeys, &punctKeys)
        read(.popups, &popups)
        read(.swipe, &swipe)
        if let on = try? c.decode(Bool.self, forKey: .trail) { trail = on ? .plain : .off } else { read(.trail, &trail) }
        read(.autocorrect, &autocorrect)
        read(.autoCap, &autoCap)
        read(.properNouns, &properNouns)
        read(.doubleSpace, &doubleSpace)
        read(.learn, &learn)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(language, forKey: .language)
        try c.encode(Dictionary(uniqueKeysWithValues: layouts.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: .layouts)
        try c.encode(colourway, forKey: .colourway)
        try c.encode(accent, forKey: .accent)
        try c.encode(keyHeight, forKey: .keyHeight)
        try c.encode(legend, forKey: .legend)
        try c.encode(numberRow, forKey: .numberRow)
        try c.encode(punctKeys, forKey: .punctKeys)
        try c.encode(popups, forKey: .popups)
        try c.encode(swipe, forKey: .swipe)
        try c.encode(trail, forKey: .trail)
        try c.encode(autocorrect, forKey: .autocorrect)
        try c.encode(autoCap, forKey: .autoCap)
        try c.encode(properNouns, forKey: .properNouns)
        try c.encode(doubleSpace, forKey: .doubleSpace)
        try c.encode(learn, forKey: .learn)
    }
}
