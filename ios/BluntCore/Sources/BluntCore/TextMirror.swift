import Foundation

/// What to do to the host's text, in order.
public enum Edit: Equatable, Sendable {
    /// Characters as deleteBackward() counts them.
    case delete(Int)
    /// Replaces the selection, if there is one.
    case insert(String)
    case moveCaret(Int)
}

/// The text around the caret as the host reports it.
public struct HostText: Equatable, Sendable {
    public var before, selected, after: String
    public init(before: String, selected: String = "", after: String = "") {
        self.before = before
        self.selected = selected
        self.after = after
    }
}

/// The session's own copy of the text around the caret. The host shows only part of its text and
/// reports it late, so typing works from this copy and reports only correct it.
/// Positions are UTF-16 offsets into `before`.
struct TextMirror {
    enum Report: Equatable {
        /// Nothing new.
        case same
        /// Older than our latest edit, or possibly so: ask again once typing pauses.
        case unclear
        /// The host showed this much more text in front of what we had.
        case longer(by: Int)
        /// Something else changed the text.
        case external
    }

    static let settleTime = 0.25

    private(set) var before = ""
    private(set) var selected = ""
    private(set) var after = ""

    private var recent: [String] = []
    private var lastEditAt = Date.distantPast
    private var retried = false

    private var original = ""
    private var touched: Int?
    /// Deletes that go to the host although there is nothing here to remove.
    private var blindDeletes = 0
    private var steps = 0

    var caret: Int { before.utf16.count }

    func index(_ offset: Int) -> String.Index { String.Index(utf16Offset: offset, in: before) }
    func text(from offset: Int) -> Substring { before[index(offset)...] }

    // MARK: editing

    mutating func begin() {
        original = before
        touched = nil
        blindDeletes = 0
        steps = 0
    }

    /// Replaces everything from `start` to the caret.
    mutating func replace(from start: Int, with text: String) {
        touched = min(touched ?? start, start)
        before = String(before[..<index(start)]) + text
    }

    mutating func insert(_ text: String) {
        selected = ""
        replace(from: caret, with: text)
    }

    /// Removes the selection or one character. The host may have text it has not shown, so it is asked even when this copy is empty.
    mutating func deleteBackward() {
        if selected.isEmpty, let last = before.last {
            replace(from: caret - String(last).utf16.count, with: "")
        } else {
            selected = ""
            blindDeletes += 1
        }
    }

    mutating func move(_ by: Int) {
        steps += by
        if by < 0 {
            let moved = before.suffix(-by)
            after = moved + selected + after
            before.removeLast(moved.count)
        } else {
            let moved = after.prefix(by)
            before += selected + moved
            after.removeFirst(moved.count)
        }
        selected = ""
        recent = []
        lastEditAt = .distantPast
    }

    /// The edits made since `begin`, as the least the host has to do.
    mutating func finish(at now: Date) -> [Edit] {
        var edits: [Edit] = []
        if blindDeletes > 0 { edits.append(.delete(blindDeletes)) }
        if let touched {
            let cut = String.Index(utf16Offset: touched, in: original)
            let old = original[cut...], new = before[index(touched)...]
            let kept = zip(old, new).prefix { $0 == $1 }.count
            let gone = old.count - kept, added = new.dropFirst(kept)
            if gone > 0 { edits.append(.delete(gone)) }
            if !added.isEmpty { edits.append(.insert(String(added))) }
        }
        if !edits.isEmpty {
            recent = recent.suffix(15) + [original]
            lastEditAt = now
        }
        if steps != 0 { edits.append(.moveCaret(steps)) }
        return edits
    }

    // MARK: listening

    mutating func receive(_ host: HostText, at now: Date) -> Report {
        let settling = now.timeIntervalSince(lastEditAt) < Self.settleTime
        let seen = host.before
        var report = Report.same
        if before.utf16.count >= seen.utf16.count, before.hasSuffix(seen), !seen.isEmpty || before.isEmpty || before.hasSuffix("\n") {
            // in step, or only the tail of what we know
        } else if settling, recent.contains(where: { $0 == seen || !seen.isEmpty && $0.hasSuffix(seen) }) {
            return .unclear
        } else if !before.isEmpty, seen.hasSuffix(before) {
            report = .longer(by: seen.utf16.count - before.utf16.count)
            before = seen
        } else if settling, !retried {
            // A mismatch right after our own edit is usually the host lagging behind.
            retried = true
            return .unclear
        } else {
            before = seen
            report = .external
        }
        if !settling { recent = [] }
        retried = false
        selected = host.selected
        after = host.after
        return report
    }
}
