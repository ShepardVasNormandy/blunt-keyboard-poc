import XCTest
@testable import BluntCore

/// What happens when the host's text, caret or field type does not match what the keyboard expects.
final class HostTests: XCTestCase {
    func testEditsAreMinimalAndCountCharacters() {
        let t = Typist()
        t.type("teh")
        XCTAssertEqual(t.session.handle(.space).edits, [.delete(2), .insert("he ")])
        let emoji = Typist()
        emoji.become("ok \u{1f468}\u{200d}\u{1f469}\u{200d}\u{1f467}")
        XCTAssertEqual(emoji.session.handle(.backspace).edits, [.delete(1)])
        XCTAssertEqual(emoji.session.handle(.backspace).edits, [.delete(1)])
        XCTAssertEqual(emoji.session.handle(.character("!")).edits, [.insert("!")])
    }

    func testDecomposedAccentsAreOneCharacterEach() {
        let t = Typist(.fr)
        t.become("un e\u{301}te\u{301}")
        t.send(.backspaceWord)
        XCTAssertEqual(t.text, "un ")
    }

    func testALateReportIsIgnoredAndAskedForAgain() {
        let t = Typist()
        t.type("teh")
        _ = t.session.handle(.space)
        let late = t.session.handle(.hostText(HostText(before: "Teh")))
        XCTAssertEqual(late.edits, [])
        XCTAssertNotNil(late.recheckAfter)
        XCTAssertTrue(t.session.view.canUndo)
        t.wait(late.recheckAfter!)
        XCTAssertNil(t.session.handle(.hostText(HostText(before: "The "))).recheckAfter)
        XCTAssertTrue(t.session.view.canUndo, "the undo survives")
    }

    func testALateReportLongerThanTheTextIsNotMistakenForMoreText() {
        let t = Typist()
        t.type("aa")
        _ = t.session.handle(.backspace)
        XCTAssertNotNil(t.session.handle(.hostText(HostText(before: "Aa"))).recheckAfter)
        XCTAssertEqual(t.session.handle(.backspace).edits, [.delete(1)])
    }

    func testAnUnknownTextIsBelievedTheSecondTime() {
        let t = Typist()
        t.type("hello")
        XCTAssertNotNil(t.session.handle(.hostText(HostText(before: "HELLO"))).recheckAfter)
        XCTAssertNil(t.session.handle(.hostText(HostText(before: "HELLO"))).recheckAfter)
        XCTAssertEqual(t.session.handle(.backspaceWord).edits, [.delete(5)])
    }

    func testAChangeFromOutsideDropsTheUndo() {
        let t = Typist()
        t.type("teh ")
        t.become("Something else ")
        XCTAssertFalse(t.session.view.canUndo)
        t.back()
        XCTAssertEqual(t.text, "Something else")
    }

    func testAClearedFieldStartsASentence() {
        let t = Typist()
        t.type("hello there")
        t.clear()
        XCTAssertEqual(t.session.view.shift, .once)
        t.type("ok")
        XCTAssertEqual(t.text, "Ok")
    }

    func testMoreTextFromTheHostKeepsTheUndo() {
        let t = Typist()
        t.become("there ")
        t.type("teh ")
        t.host.before = "Once more " + t.host.before
        t.pause()
        XCTAssertTrue(t.session.view.canUndo)
        t.back()
        XCTAssertEqual(t.text, "Once more there teh")
        t.type(" ")
        XCTAssertEqual(t.text, "Once more there teh ", "put back, then space keeps it, at the new position")
    }

    func testDeletingBeyondWhatTheHostShows() {
        let t = Typist()
        XCTAssertEqual(t.session.handle(.backspace).edits, [.delete(1)])
        XCTAssertEqual(t.session.handle(.backspaceWord).edits, [.delete(1)])
    }

    func testSelection() {
        let t = Typist()
        _ = t.session.handle(.hostText(HostText(before: "teh ", selected: "old", after: " end")))
        XCTAssertEqual(t.session.handle(.character("n")).edits, [.insert("n")])
        _ = t.session.handle(.hostText(HostText(before: "teh", selected: "old")))
        t.wait(1)
        _ = t.session.handle(.hostText(HostText(before: "teh", selected: "old")))
        XCTAssertEqual(t.session.handle(.space).edits, [.insert(" ")], "a space replaces the selection and corrects nothing")
        t.wait(1)
        _ = t.session.handle(.hostText(HostText(before: "teh", selected: "old")))
        XCTAssertEqual(t.session.handle(.backspace).edits, [.delete(1)])
    }

    func testMovingTheCaret() {
        let t = Typist()
        t.type("hello world")
        XCTAssertFalse(t.bar.isEmpty)
        t.send(.moveCaret(-3))
        XCTAssertEqual(t.host.before, "Hello wo")
        XCTAssertEqual(t.bar, [], "nothing is offered in the middle of a word")
        t.send(.moveCaret(3))
        t.type(" ")
        XCTAssertEqual(t.text, "Hello world ")
    }

    func testDeclinedCapitalReturnsWhenTheCaretMoves() {
        let t = Typist()
        t.become("One. ", after: "two")
        XCTAssertEqual(t.session.view.shift, .once)
        t.send(.shift)
        XCTAssertEqual(t.session.view.shift, .off)
        t.send(.moveCaret(1))
        t.send(.moveCaret(-1))
        XCTAssertEqual(t.session.view.shift, .once)
    }

    func testFieldsThatWantNoHelp() {
        for traits in [HostTraits(autocorrect: false), HostTraits(kind: .email), HostTraits(kind: .url)] {
            let t = Typist()
            t.send(.traits(traits))
            t.type("teh paris zorblax zorblax ")
            XCTAssertEqual(t.text, "teh paris zorblax zorblax ")
            XCTAssertEqual(t.session.memory.learned, [], "nothing is learned there")
        }
        let t = Typist()
        t.send(.traits(HostTraits(autocap: false)))
        t.type("teh ")
        XCTAssertEqual(t.text, "the ")
    }

    func testNumberFieldsOpenOnNumbers() {
        let t = Typist()
        t.send(.traits(HostTraits(kind: .number)))
        XCTAssertEqual(t.session.view.layer, .numbers)
    }

    /// Whatever is typed, a host that lags and hides text must end up with the same text as one that does not.
    func testRandomTypingIsTheSameOnEveryHost() {
        var random = SeededGenerator(state: 7)
        for language in [Language.en, .fr] {
            for round in 0..<5 {
                let hosts = [(0, 10_000), (1, 10_000), (4, 8), (2, 3)].map { Typist(language, lag: $0.0, window: $0.1) }
                var script = ""
                for _ in 0..<60 {
                    let roll = Int.random(in: 0..<100, using: &random)
                    let slot = Int.random(in: 0..<3, using: &random)
                    let ch = "eeeaaoinstrhlducmé'.,!?:".randomElement(using: &random)!
                    let word = ["hello", "paris", "maison", "the", "est"].randomElement(using: &random)!
                    for t in hosts {
                        switch roll {
                        case ..<60: t.type(String(ch))
                        case ..<78: t.type(" ")
                        case ..<88: t.back()
                        case ..<91: t.send(.pick(slot))
                        case ..<94: t.swipe(word)
                        case ..<95: t.send(.backspaceWord)
                        case ..<97: t.send(.shift)
                        case ..<98: t.type("\n")
                        default: t.pause()
                        }
                    }
                    script += "\(roll)/\(slot)\(ch)\(word) "
                    for t in hosts.dropFirst() where t.text != hosts[0].text {
                        return XCTFail("\(language) round \(round): \(t.text.debugDescription) is not \(hosts[0].text.debugDescription) after \(script)")
                    }
                }
            }
        }
    }
}

struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 { // splitmix64
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
}
