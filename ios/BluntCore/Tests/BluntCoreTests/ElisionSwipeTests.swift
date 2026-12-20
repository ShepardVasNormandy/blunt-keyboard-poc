import XCTest
@testable import BluntCore

/// One stroke for an elision and the word after it, against the real French pack.
final class ElisionSwipeTests: XCTestCase {
    private let pack = try! LanguagePack.bundled(.fr)
    private lazy var engine = makeEngine(pack, .azerty)

    private func typist(_ before: String = "") -> Typist {
        let t = Typist(.fr, realPacks: true)
        t.type(before)
        return t
    }

    private func swiped(_ path: String, after before: String = "") -> String {
        let t = typist(before)
        t.swipe(path)
        return t.text
    }

    func testCommonPairsSwipeInOneStroke() {
        for (path, before, want) in [
            ("cest", "", "C'est "), ("jai", "", "J'ai "), ("lhomme", "", "L'homme "), ("quil", "", "Qu'il "),
            ("daccord", "", "D'accord "), ("nest", "ce ", "Ce n'est "), ("sil", "", "S'il "), ("jusqua", "", "Jusqu'à "),
            ("cest", "oui ", "Oui c'est "), ("jai", "et ", "Et j'ai "), ("lhomme", "voici ", "Voici l'homme "),
        ] { XCTAssertEqual(swiped(path, after: before), want) }
    }

    /// m-a is ma or m'a, t-e-s is très, tes or t'es: the words before decide, and the others stay offered.
    func testPairsThatShareTheirPathWithWordsTakeTheContext() {
        XCTAssertEqual(swiped("ma", after: "il "), "Il m'a ")
        XCTAssertEqual(swiped("ma", after: "c'est "), "C'est ma ")
        XCTAssertEqual(swiped("tes", after: "tu "), "Tu t'es ")
        let t = typist()
        t.swipe("tes")
        XCTAssertEqual(t.text, "Très ")
        XCTAssertTrue(t.bar.contains("T'es"), "\(t.bar)")
    }

    func testPairsBeyondTheStoredFollowers() {
        for (elision, word) in [("l'", "hôpital"), ("d'", "habitude")] {
            XCTAssertFalse(pack.followers(pack.id(of: elision)!).contains { $0.id == pack.id(of: word) }, "\(word) is not a stored follower")
        }
        XCTAssertEqual(swiped("lhopital"), "L'hôpital ")
        XCTAssertEqual(swiped("dhabitude"), "D'habitude ")
    }

    func testOrdinaryWordsStay() {
        for (path, before, want) in [("est", "", "Est "), ("est", "il ", "Il est "), ("lait", "du ", "Du lait "), ("son", "", "Son "), ("dans", "", "Dans ")] {
            XCTAssertEqual(swiped(path, after: before), want)
        }
    }

    func testTappedPairsStillGetTheirApostrophe() {
        let t = typist("cest ")
        XCTAssertEqual(t.text, "C'est ")
        t.type("lhopital ")
        XCTAssertEqual(t.text, "C'est l'hôpital ")
    }

    func testNoSecondElisionAfterATypedOne() {
        let t = typist("l'")
        t.swipe("homme")
        XCTAssertEqual(t.text, "L'homme ")
        XCTAssertTrue(engine.decodeSwipe(path("homme"), engine.context(.word("l'"))).allSatisfy { !$0.word.contains("'") })
    }

    func testCapitalsFollowTheSentence() {
        let t = typist()
        t.swipe("cest")
        t.swipe("vrai")
        t.type(". ")
        t.swipe("cest")
        XCTAssertEqual(t.text, "C'est vrai. C'est ")
        t.send(.shift)
        t.send(.shift)
        t.swipe("jai")
        XCTAssertEqual(t.text, "C'est vrai. C'est J'AI ")
    }

    func testLearnsBothTokensAndThePair() {
        let t = typist("bon ")
        t.swipe("cest")
        t.swipe("vrai")
        let pairs = Set(t.session.memory.pairs.map { "\($0.previous) \($0.word)" })
        XCTAssertEqual(pairs, ["bon c'", "c' est", "est vrai"], "the next word follows est")
        XCTAssertEqual(Set(t.session.memory.usage.map(\.word)), ["bon", "c'", "est", "vrai"])
    }

    func testOneDeleteTakesTheWholePairBack() {
        let t = typist("bon ")
        let before = t.session.memory
        t.swipe("cest")
        XCTAssertEqual(t.text, "Bon c'est ")
        t.back()
        XCTAssertEqual(t.text, "Bon ")
        XCTAssertEqual(t.session.memory, before)
    }

    func testAlternativesMixPairsAndWords() {
        let found = engine.decodeSwipe(path("ma"), engine.context(.unknown)).map(\.word)
        XCTAssertTrue(found.contains("ma") && found.contains("m'a"), "\(found)")

        let t = typist("il ")
        t.swipe("ma")
        XCTAssertEqual(t.text, "Il m'a ")
        t.pick("ma")
        XCTAssertEqual(t.text, "Il ma ")
        XCTAssertEqual(Set(t.session.memory.pairs.map { "\($0.previous) \($0.word)" }), ["il ma"])
        t.pick("m'a")
        XCTAssertEqual(t.text, "Il m'a ")
        XCTAssertEqual(Set(t.session.memory.pairs.map { "\($0.previous) \($0.word)" }), ["il m'", "m' a"])
    }

    /// Blocking works as it does for tapped suggestions: the pair itself, or the word after the elision.
    func testBlocking() {
        for blocked in ["c'est", "est"] {
            let t = typist()
            t.session.block(blocked)
            t.swipe("cest")
            XCTAssertFalse(t.text.lowercased().hasPrefix("c'est"), "\(blocked): \(t.text)")
            t.type(" ")
            t.type("cest ")
            XCTAssertFalse(t.text.lowercased().contains("c'est"), "\(blocked): \(t.text)")
        }
    }

    private func path(_ letters: String) -> [Point] {
        let centres = Layout.of(.azerty).idealCentres()
        let corners = letters.map { centres[$0]! }
        var points = [corners[0]]
        for (a, b) in zip(corners, corners.dropFirst()) {
            for i in 1...8 { points.append(Point(a.x + (b.x - a.x) * Double(i) / 8, a.y + (b.y - a.y) * Double(i) / 8)) }
        }
        return points
    }
}
