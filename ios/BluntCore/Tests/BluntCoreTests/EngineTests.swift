import XCTest
@testable import BluntCore

/// The checks of tools/eval.mjs.
final class EngineTests: XCTestCase {
    private let engine = makeEngine(try! .bundled(.en), .qwerty)
    private let now = Date(timeIntervalSince1970: 0)

    private func fix(_ typed: String, _ mode: Settings.Autocorrect = .careful) -> String {
        engine.decide(typed, engine.context(.unknown), mode).word
    }

    func testFixesSlips() {
        for (typed, want) in [
            ("teh", "the"), ("thier", "their"), ("recieve", "receive"), ("definately", "definitely"), ("tomorow", "tomorrow"),
            ("dont", "don't"), ("im", "i'm"), ("cant", "can't"), ("thats", "that's"), ("wirld", "world"), ("becuase", "because"),
            ("helllo", "hello"), ("wich", "which"), ("freind", "friend"), ("fuckign", "fucking"), ("bullshti", "bullshit"), ("thr", "the"),
        ] { XCTAssertEqual(fix(typed), want) }
    }

    func testLeavesWordsAndAbbreviationsAlone() {
        for typed in """
            fuck shit fucking bollocks wanker motherfucker lol gonna wanna tbh ur u ok omg ty np ofc hbu xkcd iOS PoC McDonald h264 well were its \
            ill hell form grey colour zzyzx qwfp omw wyd ikr rly fml gtg thx pls plz idk smh imo ngl af rn bc k kk hmm ugh meh nah yep yup yeah \
            haha hahaha lmao wtf stfu ffs bro sis fam sus yolo btw fyi
            """.split(separator: " ").map(String.init) { XCTAssertEqual(fix(typed), typed) }
    }

    func testModes() {
        XCTAssertEqual(fix("teh", .off), "teh")
        XCTAssertEqual(fix("thr", .assertive), "the")
    }

    func testMemoryOverrulesTheDictionary() {
        engine.update { $0.keep("teh", at: now) }
        XCTAssertEqual(fix("teh"), "teh", "a kept word is never corrected")
        engine.update { $0.forget("teh") }
        XCTAssertEqual(fix("teh"), "the", "forgetting it brings the fix back")

        func offered(_ word: String, for typed: String) -> Bool { engine.suggest(typed, engine.context(.unknown)).contains { $0.word == word } }
        engine.update { $0.seen("enzoo", after: "hi", at: now) }
        XCTAssertFalse(engine.isKnown("enzoo"))
        engine.update { $0.seen("enzoo", after: "hi", at: now) }
        XCTAssertTrue(engine.isKnown("enzoo"), "a word used twice is learned")
        XCTAssertTrue(offered("enzoo", for: "enz"))

        XCTAssertTrue(offered("the", for: "th"))
        engine.update { $0.block("the") }
        XCTAssertFalse(offered("the", for: "th"))
        XCTAssertNotEqual(fix("teh"), "the")
        engine.update { $0.unblock("the") }
        XCTAssertEqual(fix("teh"), "the")
    }

    func testCasing() {
        for (word, want) in [
            ("paris", "Paris"), ("i", "I"), ("i'm", "I'm"), ("iphone", "iPhone"), ("monday", "Monday"), ("paris's", "Paris's"), ("the", "the"), ("will", "will"),
            ("mark", "mark"), ("ok", "ok"), ("sam", "sam"), ("grey", "grey"), ("may", "may"), ("us", "us"), ("it", "it"),
        ] { XCTAssertEqual(engine.casedForm(word), want) }
        engine.update { $0.keep("enzo", form: "Enzo", at: now) }
        XCTAssertEqual(engine.casedForm("enzo"), "Enzo")
    }

    func testPrediction() {
        XCTAssertEqual(engine.predict(engine.context(.word("thank")), limit: 1).first?.word, "you")
        for _ in 0..<3 { engine.update { $0.seen("kindly", after: "thank", at: now) } }
        XCTAssertTrue(engine.predict(engine.context(.word("thank"))).contains { $0.word == "kindly" })
    }
}
