public struct Point: Equatable, Sendable {
    public var x, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

public struct Layout: Sendable {
    public enum ID: String, Codable, CaseIterable, Sendable { case qwerty, azerty, qwertz }

    public let id: ID
    public let name: String
    public let rows: [String]

    public static let all: [Layout] = [
        Layout(id: .qwerty, name: "QWERTY", rows: ["qwertyuiop", "asdfghjkl", "zxcvbnm"]),
        Layout(id: .azerty, name: "AZERTY", rows: ["azertyuiop", "qsdfghjklm", "wxcvbn'"]),
        Layout(id: .qwertz, name: "QWERTZ", rows: ["qwertzuiop", "asdfghjkl", "yxcvbnm"]),
    ]

    public static func of(_ id: ID) -> Layout { all.first { $0.id == id }! }

    public static let numberRow = "1234567890"
    public static let numbers = ["1234567890", "-/:;()\u{20ac}&@\"", ".,?!'"]
    public static let symbols = ["[]{}#%^*+=", "_\\|~<>$\u{a3}\u{a5}\u{2022}", ".,?!'"]

    /// Hold a key to get these.
    public static let variants: [Character: String] = [
        "a": "àâäæáã", "c": "ç", "e": "éèêë", "i": "îïí", "n": "ñ", "o": "ôöœóõ", "s": "ß", "u": "ùûüú", "y": "ÿ",
        "'": "\u{2019}\u{2018}`", "\"": "\u{201c}\u{201d}«»", ".": "…", "-": "–—", "?": "¿", "!": "¡",
        "\u{20ac}": "$£¥", "&": "§", "0": "°", "/": "\\",
    ]

    /// Letter centres in key widths for evenly spaced keys. A drawn keyboard passes its own.
    public func idealCentres(rowPitch: Double = 1.3) -> [Character: Point] {
        var centres: [Character: Point] = [:]
        for (r, row) in rows.enumerated() {
            let offset = Double(10 - row.count) / 2
            for (i, ch) in row.enumerated() where ("a"..."z").contains(ch) {
                centres[ch] = Point(offset + Double(i) + 0.5, (Double(r) + 0.5) * rowPitch)
            }
        }
        return centres
    }
}

/// Colours for the keys only: the system keyboard's own background shows around them.
/// Each has a light and a dark version, picked by the phone's appearance. Colours are "#rrggbb".
public enum Colourway: String, Codable, CaseIterable, Sendable {
    case system, carbon, laser

    public struct Palette: Equatable, Sendable {
        public let key, ink, mod, modInk, accent: String
    }

    public var name: String { rawValue.capitalized }

    public func palette(dark: Bool) -> Palette {
        switch (self, dark) {
        case (.system, false): Palette(key: "#ffffff", ink: "#000000", mod: "#ffffff", modInk: "#000000", accent: "#0088ff")
        case (.system, true): Palette(key: "#464648", ink: "#ffffff", mod: "#464648", modInk: "#ffffff", accent: "#0091ff")
        case (.carbon, false): Palette(key: "#f5f2ec", ink: "#26282b", mod: "#45484d", modInk: "#ffa04a", accent: "#f27a1a")
        case (.carbon, true): Palette(key: "#4a4d52", ink: "#f4f1ea", mod: "#2f3134", modInk: "#ff9a3d", accent: "#f27a1a")
        case (.laser, false): Palette(key: "#f7f2ff", ink: "#3a1d72", mod: "#5d33b0", modInk: "#8ff6ff", accent: "#e23db9")
        case (.laser, true): Palette(key: "#3b2569", ink: "#f3e9ff", mod: "#56308f", modInk: "#7ff3ff", accent: "#ff4fd8")
        }
    }
}
