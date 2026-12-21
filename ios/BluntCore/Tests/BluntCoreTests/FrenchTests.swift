import XCTest
@testable import BluntCore

/// French against the small hand-made pack in Fixtures/fr-mini.json.
final class FrenchTests: XCTestCase {
    private let engine = makeEngine(try! frenchPack(), .azerty)

    private func typed(_ keys: String) -> String {
        let t = Typist(.fr)
        t.type(keys)
        return t.text
    }

    func testPackFoldsTheWayTheEngineDoes() throws {
        for pack in [try frenchPack(), try .bundled(.en)] {
            for id in 0..<pack.count {
                let word = pack.word(id), own = Spelling(word, foldingAccents: true), packed = pack.spelling(id)
                let base = (0..<packed.count).map { packed.base[$0] }, marks = (0..<packed.count).map { packed.marks[$0] }
                guard own.base == base, own.marks == marks, pack.id(of: word) == id else { return XCTFail(word) }
            }
        }
    }

    func testMissingAndWrongAccents() {
        for (slip, want) in [
            ("ete", "Été "), ("garcon", "Garçon "), ("ca", "Ça "), ("tres", "Très "), ("meme", "Même "), ("foret", "Forêt "), ("hopital", "Hôpital "),
            ("étè", "Été "), ("eleve", "Élève "), ("coeur", "Cœur "), ("oeuf", "Œuf "), ("ETE", "ÉTÉ "),
        ] { XCTAssertEqual(typed(slip + " "), want) }
    }

    func testBareFormsThatAreWordsStayAndTheirTwinIsOffered() {
        for (bare, twin) in [("a", "À"), ("ou", "Où"), ("la", "Là"), ("sur", "Sûr"), ("mais", nil), ("peche", nil)] as [(String, String?)] {
            let t = Typist(.fr)
            t.type(bare)
            if let twin { XCTAssertTrue(t.bar.contains(twin), "\(twin) in \(t.bar)") }
            if bare != "peche" {
                t.type(" ")
                XCTAssertEqual(t.text, capitalise(bare) + " ")
            }
        }
    }

    func testAssertiveModeKeepsThemToo() {
        let t = Typist(.fr)
        t.session.settings.autocorrect = .assertive
        t.type("jusqu'a la ")
        XCTAssertEqual(t.text, "Jusqu'a la ")
        t.type("ete ")
        XCTAssertEqual(t.text, "Jusqu'a la \u{e9}t\u{e9} ")
    }

    func testPickingTheTwin() {
        let t = Typist(.fr)
        t.type("il va a")
        t.pick("à")
        XCTAssertEqual(t.text, "Il va à ")
    }

    func testSlipsWithAccentsInThem() {
        XCTAssertEqual(typed("garcpn "), "Garçon ", "a missed key and a missing accent")
        XCTAssertEqual(typed("maoson "), "Maison ")
    }

    func testElisionIsItsOwnToken() {
        for text in ["l'homme ", "j'ai ", "qu'il ", "d'accord ", "jusqu'à ", "l\u{2019}homme "] { XCTAssertEqual(typed(text), capitalise(text)) }
        XCTAssertEqual(typed("jusqi "), "Jusqi ", "an elision is not a finished word")
        XCTAssertEqual(typed("l'hopital "), "L'hôpital ")
        XCTAssertEqual(typed("l'italie "), "L'Italie ")
        XCTAssertEqual(typed("qu'l'ecole "), "Qu'l'école ", "one after the other")
    }

    func testUndoInsideAnElisionKeepsIt() {
        let t = Typist(.fr)
        t.type("l'ecole ")
        t.back()
        XCTAssertEqual(t.text, "L'ecole")
        t.type(" ")
        XCTAssertEqual(t.text, "L'ecole ")
        XCTAssertEqual(t.session.memory.learned.map(\.word), ["ecole"])
    }

    func testElisionGivesTheContext() {
        let t = Typist(.fr)
        t.type("j'")
        XCTAssertEqual(t.bar[1], "ai")
        t.pick("ai")
        XCTAssertEqual(t.text, "J'ai ")
        XCTAssertEqual(t.session.memory.pairs, [MemorySummary.Pair(previous: "j'", word: "ai", uses: 1)])
        t.type("c'")
        XCTAssertEqual(t.bar[1], "est")
    }

    func testFixedApostrophesAreOneWord() {
        for word in ["aujourd'hui", "quelqu'un", "presqu'île"] {
            XCTAssertEqual(typed(word + " "), capitalise(word) + " ")
            XCTAssertTrue(engine.inDictionary(word))
        }
        XCTAssertEqual(typed("aujourdhui "), "Aujourd'hui ")
        XCTAssertEqual(typed("presquile "), "Presqu'île ")
        let t = Typist(.fr)
        t.type("aujourd'hui ")
        XCTAssertEqual(t.session.memory.usage.map(\.word), ["aujourd'hui"])
    }

    func testForgottenApostrophe() {
        for (slip, want) in [("jai", "J'ai "), ("cest", "C'est "), ("cetait", "C'était "), ("quil", "Qu'il "), ("lhomme", "L'homme "), ("daccord", "D'accord "), ("litalie", "L'Italie ")] {
            XCTAssertEqual(typed(slip + " "), want)
        }
        for word in ["lait ", "dans ", "lol ", "mai ", "dac ", "mdr "] { XCTAssertEqual(typed(word), capitalise(word)) }
        let t = Typist(.fr)
        t.type("jai ")
        XCTAssertEqual(t.session.memory.pairs, [MemorySummary.Pair(previous: "j'", word: "ai", uses: 1)])
        t.back()
        XCTAssertEqual(t.text, "Jai")
        XCTAssertEqual(t.session.memory.pairs, [])
    }

    func testPickedElisionTakesNoSpace() {
        let t = Typist(.fr)
        t.type("tout jusq")
        t.pick("jusqu'")
        XCTAssertEqual(t.text, "Tout jusqu'")
        t.type("a ")
        XCTAssertEqual(t.text, "Tout jusqu'a ")
    }

    func testHyphenatedWords() {
        XCTAssertEqual(typed("peut-etre "), "Peut-être ")
        XCTAssertEqual(typed("peutetre "), "Peut-être ")
        let t = Typist(.fr)
        t.type("rend")
        t.pick("Rendez-vous")
        XCTAssertEqual(t.text, "Rendez-vous ")
    }

    func testSpaceBeforeMarks() {
        for (marks, want) in [("!", "Bonjour ! "), ("?", "Bonjour ? "), (":", "Bonjour : "), (";", "Bonjour ; "), (",", "Bonjour, "), (".", "Bonjour. "), ("?!", "Bonjour ?! ")] {
            let t = Typist(.fr)
            t.swipe("bonjour")
            t.type(marks)
            XCTAssertEqual(t.text, want)
        }
        let english = Typist(.en)
        english.swipe("hello")
        english.type("!")
        XCTAssertEqual(english.text, "Hello! ")
    }

    func testSwipesRunThroughPlainLetters() {
        for (path, want) in [("garcon", "Garçon "), ("foret", "Forêt "), ("coeur", "Cœur "), ("oeuvre", "Œuvre "), ("peutetre", "Peut-être "), ("aujourdhui", "Aujourd'hui ")] {
            let t = Typist(.fr)
            t.swipe(path)
            XCTAssertEqual(t.text, want)
        }
        let t = Typist(.fr)
        t.type("l'")
        t.swipe("homme")
        XCTAssertEqual(t.text, "L'homme ", "no space after an elision")
    }

    func testEnglishRulesStayOut() {
        XCTAssertEqual(engine.casedForm("i"), "i")
        XCTAssertEqual(engine.casedForm("paris's"), "paris's")
        for word in ["im", "ive", "cant", "wont"] { XCTAssertNotEqual(engine.decide(word, engine.context(.unknown), .careful).why, "apostrophe") }
    }

    func testAccentsAreOrdinaryLettersInEnglish() {
        let english = makeEngine(try! .bundled(.en), .qwerty)
        XCTAssertEqual(english.decide("caf\u{e9}", english.context(.unknown), .careful).word, "caf\u{e9}")
        XCTAssertEqual(english.suggest("\u{e9}t\u{e9}", english.context(.unknown)).filter { $0.cost < 6 }, [])
    }

    func testUserWordsWithAccents() {
        let t = Typist(.fr)
        t.type("tout zoé zoé ")
        XCTAssertTrue(t.status.hasPrefix("Learned"))
        t.type("zoe ")
        XCTAssertEqual(t.text, "Tout zoé zoé zoé ")
        t.swipe("zoe")
        XCTAssertEqual(t.text, "Tout zoé zoé zoé zoé ")
    }

    func testSwitchingLanguage() throws {
        let store = MemoryStore()
        let t = Typist(.en, store: store)
        t.session.setShortcut("cad", to: "c'est-\u{e0}-dire")
        t.type("ok zorblax zorblax teh ")
        t.send(.language(.fr))
        XCTAssertEqual(t.session.settings.layout.id, .azerty)
        XCTAssertEqual(t.session.memory.learned, [], "memory is per language")
        XCTAssertFalse(t.session.view.canUndo)
        t.type("foret teh cad ")
        XCTAssertEqual(t.text, "Ok zorblax zorblax the forêt teh c'est-\u{e0}-dire ", "shortcuts are shared")
        t.send(.language(.en))
        XCTAssertEqual(t.session.settings.layout.id, .qwerty)
        XCTAssertEqual(t.session.memory.learned.map(\.word), ["zorblax"])
        XCTAssertTrue(t.session.hasUnsavedChanges)
        try t.session.save()
        XCTAssertFalse(t.session.hasUnsavedChanges)
        XCTAssertEqual(Set(store.files.keys), ["settings", "shortcuts", "memory.en", "memory.fr"])
    }
}
