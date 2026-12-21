import XCTest

@MainActor
final class KeyboardTests: XCTestCase {
    private let app = BluntKeyboard.app
    private func key(_ name: String) -> XCUIElement { BluntKeyboard.key(name) }

    override func setUp() {
        continueAfterFailure = false
    }

    func testTapsCorrectATypoAndOneDeleteTakesItBack() throws {
        let field = try BluntKeyboard.open(in: "field.normal")
        XCTAssertLessThan(field.frame.maxY, key("q").frame.minY, "The keyboard hides the field")
        BluntKeyboard.type("teh ")
        expect(field, toRead: "The ")
        key("delete").tap()
        expect(field, toRead: "Teh")
    }

    func testACorrectionSaysSoInTheSuggestionRowWithUndo() throws {
        let field = try BluntKeyboard.open(in: "field.normal")
        BluntKeyboard.type("teh ")
        expect(field, toRead: "The ")
        let undo = app.buttons["bar.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["bar.message"].label.contains("\u{2192} The"), app.staticTexts["bar.message"].label)
        undo.tap()
        expect(field, toRead: "Teh")
        BluntKeyboard.type("a")
        XCTAssertFalse(app.staticTexts["bar.message"].exists, "The message outstayed the next key")
        XCTAssertTrue(app.buttons["suggestion.1"].exists)
    }

    /// The keyboard's background is clear; a touch in a gap must still reach the nearest key.
    func testATapBetweenKeysTypesTheNearerOne() throws {
        let field = try BluntKeyboard.open(in: "field.literal")
        let g = key("g").frame, h = key("h").frame, t = key("t").frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: (g.maxX + h.minX) / 2 + 1, dy: h.midY)).tap()
        origin.withOffset(CGVector(dx: t.midX, dy: (t.maxY + g.minY) / 2 - 1)).tap()
        expect(field, toRead: "ht")
    }

    func testASwipeTypesAWord() throws {
        let field = try BluntKeyboard.open(in: "field.normal")
        try BluntKeyboard.swipe("hello")
        expect(field, toRead: "Hello ")
    }

    func testEveryTrailStillTypesAWord() throws {
        let field = try BluntKeyboard.open(in: "field.normal")
        BluntKeyboard.choose(trail: "Rainbow")
        try BluntKeyboard.swipe("hello")
        expect(field, toRead: "Hello ")
        BluntKeyboard.choose(trail: "Sparkly")
        try BluntKeyboard.swipe("world")
        expect(field, toRead: "Hello world ")
        BluntKeyboard.choose(trail: "Plain")
    }

    func testFrenchPutsTheAccentsIn() throws {
        let field = try BluntKeyboard.open(in: "field.normal")
        key("language").tap()
        XCTAssertTrue(key("language").wait(for: \.label, toEqual: "FR", timeout: 5))
        XCTAssertTrue(key("q").frame.minX < key("s").frame.minX && key("q").frame.minY > key("a").frame.minY, "French is not AZERTY")
        BluntKeyboard.type("ete ")
        expect(field, toRead: "\u{c9}t\u{e9} ")
        try BluntKeyboard.switchLanguage(to: "EN")
    }

    func testTheLanguageKeyGoesRoundEnglishFrenchAndBoth() throws {
        _ = try BluntKeyboard.open(in: "field.normal")
        for (label, name) in [("FR", "Fran\u{e7}ais"), ("EN+FR", "English \u{b7} Fran\u{e7}ais"), ("EN", "English")] {
            key("language").tap()
            XCTAssertTrue(key("language").wait(for: \.label, toEqual: label, timeout: 5))
            XCTAssertEqual(key("space").value as? String, name)
        }
        try BluntKeyboard.switchLanguage(to: "EN+FR")
        let q = key("q").frame, w = key("w").frame, a = key("a").frame
        XCTAssertTrue(q.maxX <= w.minX + 1 && abs(q.midY - w.midY) < 1 && q.maxY <= a.minY + 1, "en+fr is not QWERTY")
        try BluntKeyboard.switchLanguage(to: "EN")
    }

    /// One sentence that starts in French and ends in English: each half gets its own language's rules,
    /// and what was typed is learned in the language it was typed in.
    func testEnFrFollowsASentenceThatSwitchesLanguage() throws {
        let field = try BluntKeyboard.open(in: "field.normal")
        try BluntKeyboard.switchLanguage(to: "EN+FR")
        BluntKeyboard.type("je pense que cest vrai but i dont know ")
        expect(field, toRead: "Je pense que c'est vrai but I don't know ")

        app.buttons["bar.options"].tap()
        XCTAssertTrue(app.buttons["tab.memory"].waitForExistence(timeout: 5))
        app.buttons["tab.memory"].tap()
        let picker = app.segmentedControls["memory.language"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["memory.usage.know"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["memory.usage.pense"].exists)
        picker.buttons["Fran\u{e7}ais"].tap()
        XCTAssertTrue(app.buttons["memory.usage.pense"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["memory.usage.know"].exists)
        app.buttons["tab.keys"].tap()
        XCTAssertTrue(key("a").waitForExistence(timeout: 5))
        try BluntKeyboard.switchLanguage(to: "EN")
    }

    func testHoldingALetterOffersItsAccents() throws {
        let field = try BluntKeyboard.open(in: "field.literal")
        key("e").press(forDuration: 1)
        expect(field, toRead: "\u{e9}")
    }

    func testNumbersGoBackToLettersAfterASpace() throws {
        let field = try BluntKeyboard.open(in: "field.normal")
        key("numbers").tap()
        BluntKeyboard.type("1 ")
        expect(field, toRead: "1 ")
        XCTAssertTrue(key("a").waitForExistence(timeout: 5))
        XCTAssertFalse(key("letters").exists)
    }

    func testOptionsSurviveRelaunchingTheApp() throws {
        _ = try BluntKeyboard.open(in: "field.normal")
        XCTAssertFalse(key("1").exists)
        try set("numberRow", on: true)
        XCTAssertTrue(key("1").waitForExistence(timeout: 5))

        app.terminate()
        _ = try BluntKeyboard.open(in: "field.normal")
        XCTAssertTrue(key("1").waitForExistence(timeout: 5), "The number row did not survive a relaunch")
        try set("numberRow", on: false)
        XCTAssertFalse(key("1").exists)
    }

    func testAnEmailFieldIsNotCorrected() throws {
        let field = try BluntKeyboard.open(in: "field.email")
        BluntKeyboard.type("teh ")
        expect(field, toRead: "teh ")
    }

    func testOptionsOfferOnlyWhatIsLeft() throws {
        _ = try BluntKeyboard.open(in: "field.normal")
        app.buttons["bar.options"].tap()
        XCTAssertTrue(app.switches["option.haptics"].waitForExistence(timeout: 5))
        let colourways = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'option.colourway.'"))
        XCTAssertEqual(colourways.allElementsBoundByIndex.map(\.identifier).sorted(),
                       ["option.colourway.carbon", "option.colourway.laser", "option.colourway.system"])
        for gone in ["option.keyHeight", "option.legend"] {
            XCTAssertFalse(app.descendants(matching: .any)[gone].exists, gone)
        }
        for gone in ["Key height", "Legends"] { XCTAssertFalse(app.staticTexts[gone].exists, gone) }
        app.buttons["tab.keys"].tap()
        XCTAssertTrue(key("a").waitForExistence(timeout: 5))
    }

    /// The simulator has no Taptic Engine, so this reads what the keyboard asked for and what came of it.
    func testHapticsFollowTheKeysAndFullAccess() throws {
        try BluntKeyboard.setFullAccess(false)
        _ = try BluntKeyboard.open(in: "field.normal")
        let probe = app.descendants(matching: .any)["haptics.probe"]
        func felt(_ tail: String) {
            let heard = expectation(for: NSPredicate(format: "value ENDSWITH %@", tail), evaluatedWith: probe)
            wait(for: [heard], timeout: 5)
        }
        key("a").tap()
        felt("tap:noFullAccess")
        key("delete").tap()
        felt("firm:noFullAccess")
        key("space").tap()
        felt("firm:noFullAccess")
        key("shift").tap()
        felt("tap:noFullAccess")
        key("numbers").tap()
        felt("tap:noFullAccess")
        key("letters").tap()
        try BluntKeyboard.swipe("hello")
        felt("hover:noFullAccess word:noFullAccess")

        app.buttons["bar.options"].tap()
        XCTAssertTrue(app.staticTexts["option.haptics.detail"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["option.haptics.detail"].label.contains("Allow Full Access"))
        app.buttons["tab.keys"].tap()
        try set("haptics", on: false)
        key("a").tap()
        felt("tap:off")
        try set("haptics", on: true)

        try BluntKeyboard.setFullAccess(true)
        addTeardownBlock { @MainActor in try? BluntKeyboard.setFullAccess(false) }
        _ = try BluntKeyboard.open(in: "field.normal")
        key("a").tap()
        felt("tap:yes")
        key("delete").tap()
        felt("firm:yes")
        try BluntKeyboard.swipe("hello")
        felt("hover:yes word:yes")
        app.buttons["bar.options"].tap()
        XCTAssertTrue(app.staticTexts["option.haptics.detail"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["option.haptics.detail"].label.contains("Allow Full Access"))
        app.buttons["tab.keys"].tap()
    }

    private func set(_ option: String, on: Bool) throws {
        app.buttons["bar.options"].tap()
        let toggle = app.switches["option.\(option)"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        if (toggle.value as? String == "1") != on { toggle.tap() }
        expect(toggle, toRead: on ? "1" : "0")
        app.buttons["tab.keys"].tap()
        XCTAssertTrue(key("a").waitForExistence(timeout: 5))
    }

    private func expect(_ field: XCUIElement, toRead text: String) {
        let arrived = expectation(for: NSPredicate(format: "value == %@", text), evaluatedWith: field)
        wait(for: [arrived], timeout: 10)
    }
}
