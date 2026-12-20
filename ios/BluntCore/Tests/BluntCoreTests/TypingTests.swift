import XCTest
@testable import BluntCore

/// The behaviour checks of tools/browser-test.mjs, against hosts that report late and show only the end of their text.
@MainActor final class TypingTests: XCTestCase {
    private func onEveryHost(_ scenario: (Typist) -> Void) {
        for (lag, window) in [(0, 1000), (1, 1000), (3, 12), (2, 5)] {
            XCTContext.runActivity(named: "reports \(lag) events late, shows \(window) characters") { _ in
                scenario(Typist(lag: lag, window: window))
            }
        }
    }

    func testCorrectionAndOneDeleteUndo() {
        onEveryHost { t in
            t.type("teh ")
            XCTAssertEqual(t.text, "The ", "sentence capital and autocorrect")
            XCTAssertEqual(t.status, "Teh \u{2192} The \u{b7} swapped letters")
            XCTAssertTrue(t.session.view.canUndo)
            t.back()
            XCTAssertEqual(t.text, "Teh", "one delete restores what was typed")
            XCTAssertEqual(t.status, "Put \u{201c}Teh\u{201d} back. Press space to keep it for good.")
            t.type(" ")
            XCTAssertEqual(t.text, "Teh ", "and space keeps it")
            XCTAssertTrue(t.status.hasPrefix("Kept"))
            t.type("teh ")
            XCTAssertEqual(t.text, "Teh teh ", "from now on")
        }
    }

    func testUndoFromTheStatusLine() {
        let t = Typist()
        t.type("teh ")
        t.send(.undo)
        XCTAssertEqual(t.text, "Teh")
        XCTAssertFalse(t.session.view.canUndo)
    }

    func testDeleteAfterPunctuationRestoresTheWord() {
        let t = Typist()
        t.type("teh.")
        XCTAssertEqual(t.text, "The.")
        t.back()
        XCTAssertEqual(t.text, "Teh")
    }

    func testUndoIsGoneOnceTypingGoesOn() {
        let t = Typist()
        t.type("teh c")
        t.back()
        XCTAssertEqual(t.text, "The ")
        t.back()
        XCTAssertEqual(t.text, "The")
    }

    func testSentences() {
        onEveryHost { t in
            t.type("i dont think its fucking paris. ok")
            XCTAssertEqual(t.text, "I don't think its fucking Paris. Ok")
        }
    }

    func testShift() {
        onEveryHost { t in
            t.type("well ")
            t.send(.shift)
            t.type("lol ")
            XCTAssertEqual(t.text, "Well Lol ", "real words and slang untouched, manual shift works")
            t.clear()
            t.send(.shift)
            t.type("hello  ")
            XCTAssertEqual(t.text, "hello. ", "declined capital is respected; double space makes a full stop")
        }
    }

    func testShiftLock() {
        let t = Typist()
        t.type("a")
        t.send(.shift)
        t.send(.shift)
        XCTAssertEqual(t.session.view.shift, .lock)
        t.type("bc")
        XCTAssertEqual(t.text, "ABC")
        t.send(.shift)
        t.type("d")
        XCTAssertEqual(t.text, "ABCd")
        t.send(.shift)
        t.wait(0.4)
        t.send(.shift)
        XCTAssertEqual(t.session.view.shift, .off, "two slow taps are not a lock")
    }

    func testPickingACompletion() {
        onEveryHost { t in
            t.type("tomor")
            XCTAssertTrue(t.bar.contains("Tomorrow"))
            t.pick("Tomorrow")
            XCTAssertEqual(t.text, "Tomorrow ")
            XCTAssertEqual(t.bar.count, 3, "next-word predictions follow")
            t.type(",")
            XCTAssertEqual(t.text, "Tomorrow, ", "punctuation hugs the picked word")
            t.clear()
            t.type("tomor")
            t.pick("Tomorrow")
            t.back()
            XCTAssertEqual(t.text, "Tomor", "delete takes the pick back")
        }
    }

    func testVerbatimPickTeachesTheWord() {
        let t = Typist()
        t.type("ok zorblax")
        t.pick("\u{201c}zorblax\u{201d}")
        XCTAssertEqual(t.text, "Ok zorblax ")
        XCTAssertTrue(t.status.hasPrefix("Learned"))
        XCTAssertEqual(t.session.memory.learned.map(\.word), ["zorblax"])
    }

    func testSpaceAfterAPickIsNotDoubled() {
        let t = Typist()
        t.type("tomor")
        t.pick("Tomorrow")
        t.type(" x")
        XCTAssertEqual(t.text, "Tomorrow x")
    }

    func testSwiping() {
        onEveryHost { t in
            t.swipe("hello")
            XCTAssertEqual(t.text, "Hello ")
            t.swipe("world")
            XCTAssertEqual(t.text, "Hello world ")
            t.type(".")
            XCTAssertEqual(t.text, "Hello world. ")
            t.swipe("fucking")
            t.swipe("brilliant")
            XCTAssertEqual(t.text, "Hello world. Fucking brilliant ")
            t.back()
            XCTAssertEqual(t.text, "Hello world. Fucking ", "delete removes the swiped word")
        }
    }

    func testSwipeAfterTappedLettersFinishesThem() {
        let t = Typist()
        t.type("teh")
        t.swipe("world")
        XCTAssertEqual(t.text, "The world ")
    }

    func testSwipeAlternatives() {
        onEveryHost { t in
            t.swipe("their")
            let first = t.text
            let other = t.bar[0]
            t.pick(other)
            XCTAssertEqual(t.text, other + " ")
            XCTAssertTrue(t.bar.map { $0 + " " }.contains(first), "the first word is offered back")
            XCTAssertEqual(t.session.memory.usage.map(\.word), [other.lowercased()], "only the chosen word counts as used")
            t.back()
            XCTAssertEqual(t.text, "")
        }
    }

    func testSwipePreview() {
        let t = Typist()
        let centres = t.session.settings.layout.idealCentres()
        t.send(.swipeProgress("the".map { centres[$0]! }))
        XCTAssertEqual(t.session.view.slots[1], ViewState.Slot(label: "The", isGhost: true))
        t.send(.pick(1))
        XCTAssertEqual(t.text, "")
    }

    func testSwipeThatMatchesNothing() {
        let t = Typist()
        t.send(.swipe([Point(1, 1), Point(1.1, 1)]))
        XCTAssertEqual(t.text, "")
        XCTAssertEqual(t.status, "No word matches that swipe.")
    }

    func testLearningAndForgetting() {
        onEveryHost { t in
            t.type("ok zorblax ")
            XCTAssertFalse(t.status.contains("Learned"))
            t.type("zorblax ")
            XCTAssertTrue(t.status.contains("Learned"), "unknown word typed twice is learned")
            t.type("zorb")
            XCTAssertTrue(t.bar.contains("zorblax"))
            XCTAssertEqual(t.session.memory.learned.map(\.word), ["zorblax"])
            t.session.forget(word: "zorblax")
            XCTAssertEqual(t.session.memory.learned, [])
            XCTAssertFalse(t.bar.contains("zorblax"))
        }
    }

    func testBlocking() {
        let t = Typist()
        t.type("tomor")
        XCTAssertEqual(t.session.view.slots.compactMap { $0 }.first { $0.label == "Tomorrow" }?.word, "tomorrow")
        t.session.block("tomorrow")
        XCTAssertFalse(t.bar.contains("Tomorrow"))
        t.clear()
        t.swipe("tomorrow")
        XCTAssertNotEqual(t.text, "Tomorrow ")
        t.session.unblock("tomorrow")
        t.clear()
        t.swipe("tomorrow")
        XCTAssertEqual(t.text, "Tomorrow ")
    }

    func testDecliningACapital() {
        onEveryHost { t in
            t.type("in paris ")
            XCTAssertEqual(t.text, "In Paris ")
            t.back()
            t.type(" paris ")
            XCTAssertEqual(t.text, "In paris paris ", "declining the capital once is remembered")
            t.session.forget(word: "paris")
            t.type("paris ")
            XCTAssertEqual(t.text, "In paris paris Paris ", "forgetting that choice brings the capital back")
        }
    }

    func testCapitalsAreLearnedMidSentenceOnly() {
        let t = Typist()
        t.type("ok ")
        for _ in 0..<2 { t.send(.shift); t.type("zorblax ") }
        t.type("zorb")
        XCTAssertTrue(t.bar.contains("Zorblax"))
        t.clear()
        for _ in 0..<2 { t.type("quizlax. ") }
        t.type("ok quizl")
        XCTAssertTrue(t.bar.contains("quizlax"))
    }

    func testNumberLayer() {
        let t = Typist()
        t.send(.layer(.numbers))
        t.type("42")
        XCTAssertEqual(t.session.view.layer, .numbers)
        t.type(" ")
        XCTAssertEqual(t.session.view.layer, .letters)
    }

    func testShortcuts() {
        onEveryHost { t in
            t.type("omw ")
            XCTAssertEqual(t.text, "On my way ")
            t.back()
            XCTAssertEqual(t.text, "Omw")
            t.clear()
            t.session.setShortcut("addr", to: "1 High Street")
            t.type("addr")
            t.pick("1 High Street")
            XCTAssertEqual(t.text, "1 High Street ")
            t.clear()
            t.session.setShortcut("omw", to: nil)
            t.type("omw ")
            XCTAssertEqual(t.text, "Omw ")
        }
    }

    func testAddressesAndHandlesAreLeftAlone() {
        onEveryHost { t in
            t.type("ok @teh www.teh teh4 ")
            XCTAssertEqual(t.text, "Ok @teh www.teh teh4 ")
        }
    }

    func testReturnStartsASentence() {
        let t = Typist()
        t.type("teh\nok")
        XCTAssertEqual(t.text, "The\nOk")
    }

    func testBackspaceWord() {
        let t = Typist()
        t.type("one two ")
        t.send(.backspaceWord)
        XCTAssertEqual(t.text, "One ")
    }

    func testOptions() {
        let t = Typist()
        t.session.settings.autocorrect = .off
        t.type("teh  ")
        XCTAssertEqual(t.text, "Teh. ")
        t.clear()
        t.session.settings.doubleSpace = false
        t.session.settings.autoCap = false
        t.type("teh  ")
        XCTAssertEqual(t.text, "teh  ")
        t.clear()
        t.session.settings.properNouns = false
        t.type("in paris i ")
        XCTAssertEqual(t.text, "in paris I ")
        t.clear()
        t.session.settings.learn = false
        t.type("zorblax zorblax ")
        XCTAssertFalse(t.session.memory.learned.contains { $0.word == "zorblax" })
    }

    func testLayoutIsASettingPerLanguage() {
        let t = Typist()
        t.session.settings.layouts[.en] = .azerty
        XCTAssertEqual(t.session.settings.layout.rows[0].first, "a")
        t.swipe("hello")
        XCTAssertEqual(t.text, "Hello ")
    }

    func testDrawnKeysReplaceTheIdealOnes() {
        let t = Typist()
        let shifted = t.session.settings.layout.idealCentres().mapValues { Point($0.x + 20, $0.y * 1.1 + 5) }
        t.session.setKeyCentres(shifted)
        t.send(.swipe("hello".map { shifted[$0]! }))
        XCTAssertEqual(t.text, "Hello ")
    }
}
