import XCTest
@testable import BluntCore

let fixtures = Bundle.module.resourceURL!.appendingPathComponent("Fixtures")

func frenchPack() throws -> LanguagePack { try LanguagePack(contentsOf: fixtures.appendingPathComponent("fr-mini.pack")) }

func makeEngine(_ pack: LanguagePack, _ layout: Layout.ID) -> Engine {
    let engine = Engine(pack: pack)
    let centres = Layout.of(layout).idealCentres()
    engine.setCentres(Layout.of(layout).rows.joined().compactMap { ch in centres[ch].map { (ch.utf16.first!, $0) } })
    return engine
}

final class MemoryStore: Store {
    var files: [String: Data] = [:]
    func read(_ key: String) -> Data? { files[key] }
    func write(_ data: Data, _ key: String) throws { files[key] = data }
}

/// A text field in another app: applies edits at once, reports its text a few events late, and only the end of it.
final class FakeHost {
    var before = "", after = ""
    let lag: Int
    let window: Int
    private var reports: [HostText] = []

    init(lag: Int, window: Int) { self.lag = lag; self.window = window }

    var text: String { before + after }
    var visible: HostText { HostText(before: String(before.suffix(window)), after: String(after.prefix(window))) }

    func apply(_ edits: [Edit]) {
        for edit in edits {
            switch edit {
            case .delete(let n): before.removeLast(min(n, before.count))
            case .insert(let s): before += s
            case .moveCaret(let n):
                let all = text, at = all.index(all.startIndex, offsetBy: min(max(before.count + n, 0), all.count))
                before = String(all[..<at])
                after = String(all[at...])
            }
        }
        if !edits.isEmpty { reports.append(visible) }
    }

    func dueReport() -> HostText? { reports.count > lag ? reports.removeFirst() : nil }
    func flush() { reports = [] }
}

/// Types on a session the way a person does, through a fake host.
final class Typist {
    let host: FakeHost
    let store: MemoryStore
    let session: TypingSession
    private final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }
    private let clock: Clock

    /// French uses the small pack in Fixtures unless `realPacks` is set.
    init(_ language: Language = .en, lag: Int = 0, window: Int = 1000, store: MemoryStore = MemoryStore(), realPacks: Bool = false) {
        host = FakeHost(lag: lag, window: window)
        self.store = store
        let clock = Clock()
        self.clock = clock
        if store.files["settings"] == nil {
            var settings = Settings()
            settings.language = language
            store.files["settings"] = try! JSONEncoder().encode(settings)
        }
        session = TypingSession(store: store, loadPack: { $0 == .fr && !realPacks ? try frenchPack() : try .bundled($0) }, clock: { clock.now })
    }

    var text: String { host.text }
    var status: String { session.view.status }
    var bar: [String] { session.view.slots.compactMap { $0?.label } }

    func wait(_ seconds: TimeInterval) { clock.now += seconds }

    func send(_ event: TypingSession.Event) {
        host.apply(session.handle(event).edits)
        while let report = host.dueReport() { host.apply(session.handle(.hostText(report)).edits) }
        wait(0.12)
    }

    /// Lets every report arrive, as it does when typing pauses.
    func pause() {
        wait(1)
        host.flush()
        host.apply(session.handle(.hostText(host.visible)).edits)
    }

    /// The text changes without the keyboard: a paste, a cleared field.
    func become(_ before: String, after: String = "") {
        wait(1)
        host.before = before
        host.after = after
        pause()
    }
    func clear() { become("") }

    /// Taps keys. A letter comes out as the shift state says, like the drawn key.
    func type(_ string: String) {
        for ch in string {
            switch ch {
            case " ": send(.space)
            case "\n": send(.return)
            default: send(.character(session.view.shift == .off ? ch : Character(String(ch).uppercased())))
            }
        }
    }
    func back() { send(.backspace) }

    func swipe(_ word: String) {
        let centres = session.settings.layout.idealCentres()
        let corners = word.map { centres[$0]! }
        var path = [corners[0]]
        for (a, b) in zip(corners, corners.dropFirst()) {
            for i in 1...8 { path.append(Point(a.x + (b.x - a.x) * Double(i) / 8, a.y + (b.y - a.y) * Double(i) / 8)) }
        }
        send(.swipeProgress(Array(path.prefix(path.count / 2))))
        send(.swipe(path))
    }

    func pick(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let slot = session.view.slots.firstIndex(where: { $0?.label == label }) else {
            return XCTFail("\(label) is not in \(bar)", file: file, line: line)
        }
        send(.pick(slot))
    }
}
