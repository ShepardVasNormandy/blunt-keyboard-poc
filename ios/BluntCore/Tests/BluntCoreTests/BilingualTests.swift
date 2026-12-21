import XCTest
@testable import BluntCore

/// en+fr: both languages at once, weighed by how French the last few words look.
final class BilingualTests: XCTestCase {
    private func typist(_ store: MemoryStore = MemoryStore()) -> Typist { Typist(.bilingual, store: store, realPacks: true) }

    func testSettingsKeepTheirModeAndDropOnesTheyDoNotKnow() throws {
        func read(_ json: String) throws -> Settings { try JSONDecoder().decode(Settings.self, from: Data(json.utf8)) }
        let french = try read(#"{"language":"fr","layouts":{"fr":"qwertz","en":"azerty"}}"#)
        XCTAssertEqual(french.mode, .fr)
        XCTAssertEqual(french.layout.id, .qwertz)
        XCTAssertEqual(try read(#"{"language":"de","layouts":{"de":"qwertz"}}"#).mode, .en)
        XCTAssertEqual(try read(#"{"language":"en+fr"}"#).layout.id, .qwerty, "en+fr starts on QWERTY")

        var settings = Settings()
        settings.mode = .bilingual
        settings.layouts = [.bilingual: .azerty, .fr: .qwerty]
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings)), settings)
    }

    func testTheLanguageKeyGoesRound() {
        let t = Typist(.en)
        var seen: [String] = []
        for _ in 0..<3 {
            t.send(.language(t.session.settings.mode.next))
            seen.append(t.session.settings.mode.name)
        }
        XCTAssertEqual(seen, ["Fran\u{e7}ais", "English \u{b7} Fran\u{e7}ais", "English"])
        XCTAssertEqual(Mode.allCases.map(\.short), ["EN", "FR", "EN+FR"])
    }

    func testEachLanguagesRulesFollowTheSentence() {
        let t = typist()
        t.type("je pense que cest vrai but i dont know ")
        XCTAssertEqual(t.text, "Je pense que c'est vrai but I don't know ")
    }

    func testAWordThatIsRealInEitherLanguageIsLeftAlone() {
        let t = typist()
        for sentence in ["the son of a friend ", "il a un son grave ", "on a dit pour toi ", "the plan is on for the weekend "] {
            t.clear()
            t.type(sentence)
            XCTAssertEqual(t.text.lowercased(), sentence)
        }
    }

    /// a, on, son, est and pour are French and English: they take the language of the words around them.
    func testWordsInBothLanguagesFollowTheirSentence() {
        let t = typist()
        t.type("je crois que son chien est la pour on a dit ")
        XCTAssertEqual(t.session.memory(of: .en).usage, [])
        XCTAssertTrue(Set(t.session.memory(of: .fr).usage.map(\.word)).isSuperset(of: ["son", "est", "pour", "on", "a"]))
        t.clear()
        t.type("my son is on a plan for me ")
        XCTAssertFalse(t.session.memory(of: .fr).pairs.contains { $0.previous == "my" || $0.previous == "is" })
        XCTAssertTrue(Set(t.session.memory(of: .en).usage.map(\.word)).isSuperset(of: ["son", "on", "a", "for"]))
    }

    func testWithNothingToGoOnItCountsAsEnglishUnlessTheWordSaysOtherwise() {
        let t = typist()
        t.type("i ")
        XCTAssertEqual(t.text, "I ")
        t.clear()
        t.type("ete ")
        XCTAssertEqual(t.text, "\u{c9}t\u{e9} ")
    }

    func testFrenchKeepsTheSpaceBeforeAMarkAndEnglishDoesNot() {
        let t = typist()
        t.type("je dis ")
        t.swipe("bonjour")
        t.type("!")
        XCTAssertEqual(t.text, "Je dis bonjour ! ")
        t.clear()
        t.type("i say ")
        t.swipe("hello")
        t.type("!")
        XCTAssertEqual(t.text, "I say hello! ")
    }

    func testElisionSwipesStillWork() {
        let t = typist()
        t.type("oui ")
        t.swipe("cest")
        XCTAssertEqual(t.text, "Oui c'est ")
    }

    func testWhatIsLearnedGoesToTheLanguageItWasTypedIn() {
        let store = MemoryStore()
        let t = typist(store)
        t.type("je vois zorblax et zorblax ")
        XCTAssertEqual(t.session.memory(of: .fr).learned.map(\.word), ["zorblax"])
        XCTAssertEqual(t.session.memory(of: .en).learned, [])
        t.clear()
        t.type("i see quuxly and quuxly ")
        XCTAssertEqual(t.session.memory(of: .en).learned.map(\.word), ["quuxly"])
        XCTAssertFalse(t.session.memory(of: .fr).learned.contains { $0.word == "quuxly" })

        try? t.session.save()
        XCTAssertNotNil(store.files["memory.en"])
        XCTAssertNotNil(store.files["memory.fr"])
        t.send(.language(.fr))
        XCTAssertEqual(t.session.memory.learned.map(\.word), ["zorblax"], "French on its own reads the same memory")
    }

    func testBlockingInEnFrBlocksInBoth() {
        let t = typist()
        t.session.block("on")
        XCTAssertEqual(t.session.memory(of: .en).blocked, ["on"])
        XCTAssertEqual(t.session.memory(of: .fr).blocked, ["on"])
        t.session.unblock("on")
        XCTAssertEqual(t.session.memory(of: .fr).blocked, [])
    }
}
