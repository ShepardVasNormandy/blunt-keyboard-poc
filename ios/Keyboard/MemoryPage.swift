import BluntCore
import UIKit

final class MemoryPage: PanelPage {
    enum Change {
        case language(Language), forgetWord(String), forgetPair(MemorySummary.Pair), unblock(String), removeShortcut(String), eraseAll
    }

    private let change: (Change) -> Void
    private var armedAt = Date.distantPast
    private var shown: (MemorySummary, Language, [Language])?

    init(theme: Theme, change: @escaping (Change) -> Void) {
        self.change = change
        super.init(theme: theme)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ m: MemorySummary, language: Language, languages: [Language], note: String = "") {
        shown = (m, language, languages)
        let offset = contentOffset
        clear()
        if languages.count > 1 {
            stack.addArrangedSubview(segments("memory.language", languages.map { ($0.name, $0) }, language) { [weak self] in
                self?.change(.language($0))
            })
        }
        hint("Everything Blunt has learned from you in \(language.name). It stays on this phone. Remove any of it.").font = Theme.ui(14)
        hint([count(m.learned.count, "learned", "learned"), count(m.pairCount, "pair", "pairs"), count(m.blocked.count, "blocked", "blocked"),
              count(m.shortcuts.count, "shortcut", "shortcuts")].joined(separator: " \u{b7} "), small: true)

        heading("Words it learned")
        hint("Not in the dictionary. A word is learned when you keep it after a correction, pick it in quotes, or type it twice.")
        list(m.learned, empty: "Nothing yet. Type a word it does not know.") { w in
            entry(w.written, count: w.isKnown ? "\u{d7}\(w.uses)" : "seen once", "Forget", id: "memory.forget.\(w.word)") { .forgetWord(w.word) }
        }

        heading("Word pairs")
        hint("What you type after what. These push your own phrasing to the front of the suggestions.")
        list(m.pairs, empty: "Nothing yet. Pairs appear as you write sentences.") { p in
            entry("\(p.previous) \u{2192} \(p.word)", count: "\u{d7}\(p.uses)", "Forget", id: "memory.pair.\(p.previous).\(p.word)") { .forgetPair(p) }
        }

        heading("Words you use most")
        hint("Dictionary words that get a boost because you use them.")
        list(m.usage, empty: "Nothing yet.") { w in
            entry(w.written, count: "\u{d7}\(w.uses)", "Forget", id: "memory.usage.\(w.word)") { .forgetWord(w.word) }
        }

        heading("Never suggest")
        hint("Hold a suggestion to send it here. Blocked words are never suggested, swiped or corrected to.")
        list(m.blocked, empty: "No blocked words. Nothing is filtered out by default, swearing included.") { w in
            entry(w, count: nil, "Allow", id: "memory.allow.\(w)") { .unblock(w) }
        }

        heading("Shortcuts")
        hint("Type the short form, press space, get the long one.")
        list(m.shortcuts, empty: "No shortcuts.") { s in
            entry("\(s.key) \u{2192} \(s.expansion)", count: nil, "Remove", id: "memory.shortcut.\(s.key)") { .removeShortcut(s.key) }
        }

        heading("Erase")
        hint("Erases what was learned in English and French, and the shortcuts.")
        let armed = Date().timeIntervalSince(armedAt) < 4
        let erase = button(armed ? "Tap again to erase everything" : "Erase all memory", id: "memory.erase", danger: true) { [weak self] in
            guard let self else { return }
            if Date().timeIntervalSince(armedAt) < 4 {
                armedAt = .distantPast
                change(.eraseAll)
            } else {
                armedAt = Date()
                rerender()
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(4))
                    self?.rerender()
                }
            }
        }
        let line = UIStackView(arrangedSubviews: [erase, UIView()])
        stack.addArrangedSubview(line)
        if !note.isEmpty { hint(note) }
        layoutIfNeeded()
        contentOffset = CGPoint(x: 0, y: min(offset.y, max(0, contentSize.height - bounds.height)))
    }

    private func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    private func rerender() {
        if let (m, language, languages) = shown { show(m, language: language, languages: languages) }
    }

    private func list<T>(_ items: [T], empty: String, _ make: (T) -> UIView) {
        card(items.isEmpty ? [emptyRow(empty)] : items.map(make))
    }

    private func emptyRow(_ text: String) -> UIView {
        let l = UILabel()
        l.text = text
        l.numberOfLines = 0
        l.font = Theme.ui(14)
        styled { l.textColor = $0.muted }
        let box = UIStackView(arrangedSubviews: [l])
        box.isLayoutMarginsRelativeArrangement = true
        box.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12)
        return box
    }

    private func entry(_ text: String, count: String?, _ action: String, id: String, _ what: @escaping () -> Change) -> UIView {
        var accessories: [UIView] = []
        if let count {
            let c = UILabel()
            c.text = count
            c.font = Theme.ui(12)
            styled { c.textColor = $0.muted }
            accessories.append(c)
        }
        accessories.append(button(action, id: id) { [weak self] in self?.change(what()) })
        let right = UIStackView(arrangedSubviews: accessories)
        right.spacing = 10
        right.alignment = .center
        return row(text, right)
    }
}
