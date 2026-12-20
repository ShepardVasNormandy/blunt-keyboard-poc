import BluntCore
import UIKit

struct Theme: Equatable {
    var board, key, ink, mod, modInk, accent, shadow: UIColor
    var keyHeight: CGFloat
    var legend: Settings.Legend
    var isDark: Bool

    init(_ settings: Settings, dark: Bool, compact: Bool) {
        isDark = dark
        legend = settings.legend
        keyHeight = compact ? min(CGFloat(settings.keyHeight), 32) : CGFloat(settings.keyHeight)
        if let palette = Colourway.all.first(where: { $0.id == settings.colourway })?.palette {
            board = UIColor(hex: palette.board)
            key = UIColor(hex: palette.key)
            ink = UIColor(hex: palette.ink)
            mod = UIColor(hex: palette.mod)
            modInk = UIColor(hex: palette.modInk)
            accent = UIColor(hex: palette.accent)
            shadow = UIColor(white: 0, alpha: board.luminance < 0.3 ? 0.6 : 0.3)
        } else if dark {
            board = UIColor(hex: "#1d2025")
            key = UIColor(hex: "#4b5059")
            ink = .white
            mod = UIColor(hex: "#2d3138")
            modInk = UIColor(hex: "#e6e8eb")
            accent = UIColor(hex: "#8c9dff")
            shadow = UIColor(white: 0, alpha: 0.6)
        } else {
            board = UIColor(hex: "#cfd3da")
            key = .white
            ink = UIColor(hex: "#14171c")
            mod = UIColor(hex: "#a9afba")
            modInk = UIColor(hex: "#14171c")
            accent = UIColor(hex: "#2f4bff")
            shadow = UIColor(red: 20 / 255, green: 23 / 255, blue: 28 / 255, alpha: 0.32)
        }
        if !settings.accent.isEmpty { accent = UIColor(hex: settings.accent) }
    }

    var accentInk: UIColor { accent.luminance > 0.55 ? UIColor(hex: "#14171c") : .white }
    var muted: UIColor { ink.withAlphaComponent(0.62) }
    var line: UIColor { ink.withAlphaComponent(0.14) }
    var pressedKey: UIColor { key.mixed(with: isDark || board.luminance < 0.3 ? .white : .black, by: 0.18) }
    var userInterfaceStyle: UIUserInterfaceStyle { board.luminance < 0.4 ? .dark : .light }

    func font(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        switch legend {
        case .system: .systemFont(ofSize: size, weight: weight)
        case .mono: .monospacedSystemFont(ofSize: size, weight: weight)
        case .rounded:
            UIFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(.rounded)
                .map { UIFont(descriptor: $0, size: size) } ?? .systemFont(ofSize: size, weight: weight)
        }
    }

    static func ui(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont { .systemFont(ofSize: size, weight: weight) }
    static func mono(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont { .monospacedSystemFont(ofSize: size, weight: weight) }
}

extension UIColor {
    convenience init(hex: String) {
        let v = UInt32(hex.drop { $0 == "#" }, radix: 16) ?? 0
        self.init(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }

    var luminance: CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    func mixed(with other: UIColor, by t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }
}
