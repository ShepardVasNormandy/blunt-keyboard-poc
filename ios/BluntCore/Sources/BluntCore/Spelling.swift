import Foundation

/// A lowercase word as UTF-16 letters without accents, with the original letter at each position.
/// "œuf" has base "oeuf" and marks "œeuf".
struct Spelling {
    var base: [UInt16] = []
    var marks: [UInt16] = []

    init(_ word: String, foldingAccents: Bool) {
        guard foldingAccents else {
            base = Array(word.utf16)
            marks = base
            return
        }
        for ch in word {
            let own = Array(String(ch).utf16)
            let plain = Self.plain(ch, own)
            base += plain
            marks += plain.count == own.count ? own : own + plain.dropFirst()
        }
    }

    /// The letters a swipe runs through.
    var letters: [UInt16] { base.filter(isSwipeLetter) }

    private static func plain(_ ch: Character, _ own: [UInt16]) -> [UInt16] {
        if ch.isASCII { return own }
        switch ch {
        case "œ": return Array("oe".utf16)
        case "æ": return Array("ae".utf16)
        case "ß": return Array("ss".utf16)
        default:
            let bare = String(ch).decomposedStringWithCanonicalMapping.utf16.filter { !(0x300...0x36f).contains($0) }
            return bare.isEmpty ? own : bare
        }
    }
}

/// The same thing without owning the letters: a word inside the pack, or a borrowed `Spelling`.
struct SpellingView {
    let base, marks: UnsafePointer<UInt16>
    let count: Int
}

extension Spelling {
    func withView<R>(_ body: (SpellingView) -> R) -> R {
        base.withUnsafeBufferPointer { b in
            marks.withUnsafeBufferPointer { m in
                guard let first = b.baseAddress, let mark = m.baseAddress else {
                    var none: UInt16 = 0
                    return withUnsafePointer(to: &none) { body(SpellingView(base: $0, marks: $0, count: 0)) }
                }
                return body(SpellingView(base: first, marks: mark, count: b.count))
            }
        }
    }
}

@inline(__always) func isSwipeLetter(_ u: UInt16) -> Bool { u >= 97 && u <= 122 }

/// Lowercase, composed accents, straight apostrophes.
func normalise(_ s: String) -> String {
    let lower = s.lowercased().precomposedStringWithCanonicalMapping
    guard lower.contains(where: { $0 == "\u{2019}" || $0 == "\u{2018}" || $0 == "`" }) else { return lower }
    return String(lower.map { $0 == "\u{2019}" || $0 == "\u{2018}" || $0 == "`" ? "'" : $0 })
}

func capitalise(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
