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

/// Colours are "#rrggbb". `stock` follows the system's light or dark appearance and has none.
public struct Colourway: Sendable {
    public struct Palette: Sendable {
        public let board, key, ink, mod, modInk, accent: String
    }

    public let id, name: String
    public let palette: Palette?

    public static let all: [Colourway] = [
        Colourway(id: "stock", name: "Stock", palette: nil),
        Colourway(id: "nine", name: "9009", palette: Palette(board: "#cfc8b8", key: "#f1ecdf", ink: "#3b3a36", mod: "#a9b79f", modInk: "#2d382a", accent: "#c9546f")),
        Colourway(id: "laser", name: "Laser", palette: Palette(board: "#1d1235", key: "#34205c", ink: "#f3e9ff", mod: "#4b2a7e", modInk: "#7ff3ff", accent: "#ff4fd8")),
        Colourway(id: "botanical", name: "Botanical", palette: Palette(board: "#dfe6dc", key: "#fbfcf8", ink: "#27402f", mod: "#5e8a68", modInk: "#f6fbf4", accent: "#2f7a48")),
        Colourway(id: "carbon", name: "Carbon", palette: Palette(board: "#232527", key: "#3a3d41", ink: "#f1f1ef", mod: "#2c2e31", modInk: "#ff9a3d", accent: "#ff8a1f")),
        Colourway(id: "oled", name: "OLED", palette: Palette(board: "#000000", key: "#17181a", ink: "#f5f6f7", mod: "#0c0d0e", modInk: "#aeb4bd", accent: "#6d86ff")),
    ]
}
