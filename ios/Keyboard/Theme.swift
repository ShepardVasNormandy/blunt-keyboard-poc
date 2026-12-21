import BluntCore
import UIKit

struct Theme: Equatable {
    var key, ink, mod, modInk, accent: UIColor
    var isDark: Bool
    var keyHeight: CGFloat

    init(_ settings: Settings, dark: Bool, compact: Bool) {
        isDark = dark
        keyHeight = compact ? 32 : 43
        let p = settings.colourway.palette(dark: dark)
        key = UIColor(hex: p.key)
        ink = UIColor(hex: p.ink)
        mod = UIColor(hex: p.mod)
        modInk = UIColor(hex: p.modInk)
        accent = UIColor(hex: settings.accent.isEmpty ? p.accent : settings.accent)
    }

    var accentInk: UIColor { accent.luminance > 0.55 ? UIColor(hex: "#14171c") : .white }
    var muted: UIColor { ink.withAlphaComponent(0.62) }
    var line: UIColor { ink.withAlphaComponent(0.14) }
    var pressedKey: UIColor { key.mixed(with: isDark ? .white : .black, by: 0.18) }
    var userInterfaceStyle: UIUserInterfaceStyle { isDark ? .dark : .light }
    /// Behind pop-ups and the cards of a sheet.
    var shadow: UIColor { UIColor(white: 0, alpha: isDark ? 0.5 : 0.22) }
    var sheet: UIColor { isDark ? UIColor(hex: "#1c1c1e") : UIColor(hex: "#f2f2f7") }

    static func ui(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont { .systemFont(ofSize: size, weight: weight) }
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
