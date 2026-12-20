import XCTest
@testable import BluntCore

final class SavingTests: XCTestCase {
    func testEverythingSurvivesARestart() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        func start() -> TypingSession { TypingSession(store: FileStore(directory: directory)) }

        let first = start()
        for ch in "ok zorblax zorblax " { _ = first.handle(ch == " " ? .space : .character(ch)) }
        first.block("which")
        first.setShortcut("brb", to: "be right back")
        first.settings.colourway = "laser"
        first.settings.autocorrect = .assertive
        first.settings.layouts[.en] = .qwertz
        try first.save()

        let second = start()
        XCTAssertEqual(second.memory, first.memory)
        XCTAssertEqual(second.settings, first.settings)
        XCTAssertFalse(second.hasUnsavedChanges)

        try second.eraseMemory()
        let third = start()
        XCTAssertEqual(third.memory.learned, [])
        XCTAssertEqual(third.memory.blocked, [])
        XCTAssertEqual(third.memory.shortcuts, [])
        XCTAssertEqual(third.settings, first.settings, "options are not memory")
    }

    func testErasingReachesTheOtherLanguage() throws {
        let t = Typist(.fr)
        t.type("zorblax zorblax ")
        t.send(.language(.en))
        try t.session.eraseMemory()
        t.send(.language(.fr))
        XCTAssertEqual(t.session.memory.learned, [])
    }

    func testReadsMemoryFromTheWebPrototype() throws {
        let store = MemoryStore()
        store.files["memory.en"] = Data(#"{"v":1,"words":{"enzoo":{"c":3,"t":1766000000000,"f":"Enzoo","k":1},"gone":{"c":0,"t":1}},"pairs":{"hi enzoo":{"c":2,"t":1766000000000}},"blocked":{"which":1},"shortcuts":{}}"#.utf8)
        let t = Typist(store: store)
        XCTAssertEqual(t.session.memory.learned, [MemorySummary.Word(word: "enzoo", written: "Enzoo", uses: 3, isKnown: true)])
        XCTAssertEqual(t.session.memory.pairs, [MemorySummary.Pair(previous: "hi", word: "enzoo", uses: 2)])
        XCTAssertEqual(t.session.memory.blocked, ["which"])
        t.type("hi ")
        XCTAssertTrue(t.bar.contains("Enzoo"))
    }

    func testDamagedFilesFallBackToDefaults() {
        let store = MemoryStore()
        store.files["settings"] = Data(#"{"autocorrect":"psychic","keyHeight":50,"layouts":{"en":"dvorak","fr":"qwerty"}}"#.utf8)
        store.files["memory.en"] = Data("not json".utf8)
        let t = Typist(store: store)
        XCTAssertEqual(t.session.settings.autocorrect, .careful)
        XCTAssertEqual(t.session.settings.layouts, [.fr: .qwerty])
        t.type("teh ")
        XCTAssertEqual(t.text, "The ")
    }

    func testRemovedOptionsAreIgnored() throws {
        let saved = #"{"legend":"mono","keyHeight":52,"numberRow":true,"autocorrect":"assertive"}"#
        let settings = try JSONDecoder().decode(Settings.self, from: Data(saved.utf8))
        var expected = Settings()
        expected.numberRow = true
        expected.autocorrect = .assertive
        XCTAssertEqual(settings, expected)
        let written = try XCTUnwrap(String(data: JSONEncoder().encode(settings), encoding: .utf8))
        XCTAssertFalse(written.contains("legend"))
        XCTAssertFalse(written.contains("keyHeight"))
    }

    func testTheOldTrailSwitchBecomesAStyle() throws {
        func trail(_ saved: String) throws -> Settings.Trail {
            try JSONDecoder().decode(Settings.self, from: Data(#"{"trail":\#(saved)}"#.utf8)).trail
        }
        XCTAssertEqual(try trail("true"), .plain)
        XCTAssertEqual(try trail("false"), .off)
        XCTAssertEqual(try trail(#""sparkly""#), .sparkly)
        XCTAssertEqual(try trail(#""confetti""#), .plain)
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: Data("{}".utf8)).trail, .plain)

        var settings = Settings()
        settings.trail = .rainbow
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings)), settings)
    }

    func testTypesWithoutADictionary() {
        struct Missing: Error {}
        let session = TypingSession(store: MemoryStore(), loadPack: { _ in throw Missing() })
        XCTAssertEqual(session.view.status, "The English dictionary did not load, so there are no suggestions.")
        XCTAssertEqual(session.handle(.character("a")).edits, [.insert("a")])
        XCTAssertEqual(session.handle(.space).edits, [.insert(" ")])
        XCTAssertEqual(session.handle(.swipe([Point(1, 1), Point(5, 1)])).edits, [])
        XCTAssertEqual(session.memory.learned, [])
    }

    func testEveryLanguageIsBundled() throws {
        for language in Language.allCases {
            let pack = try LanguagePack.bundled(language)
            XCTAssertEqual(pack.language, language)
            XCTAssertGreaterThan(pack.count, 50_000)
        }
    }

    func testRejectsFilesThatAreNotPacks() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try LanguagePack(contentsOf: url))
        let good = try Data(contentsOf: fixtures.appendingPathComponent("fr-mini.pack"))
        for bad in [Data(), Data("BLUNTPK1".utf8), good.dropLast(4), Data(repeating: 7, count: 4096)] {
            try bad.write(to: url)
            XCTAssertThrowsError(try LanguagePack(contentsOf: url))
        }
        try good.write(to: url)
        XCTAssertEqual(try LanguagePack(contentsOf: url).language, .fr)
    }
}
