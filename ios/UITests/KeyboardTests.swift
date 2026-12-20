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
        key("language").tap()
        XCTAssertTrue(key("language").wait(for: \.label, toEqual: "EN", timeout: 5))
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
        try setNumberRow(on: true)
        XCTAssertTrue(key("1").waitForExistence(timeout: 5))

        app.terminate()
        _ = try BluntKeyboard.open(in: "field.normal")
        XCTAssertTrue(key("1").waitForExistence(timeout: 5), "The number row did not survive a relaunch")
        try setNumberRow(on: false)
        XCTAssertFalse(key("1").exists)
    }

    func testAnEmailFieldIsNotCorrected() throws {
        let field = try BluntKeyboard.open(in: "field.email")
        BluntKeyboard.type("teh ")
        expect(field, toRead: "teh ")
    }

    private func setNumberRow(on: Bool) throws {
        app.buttons["bar.options"].tap()
        let toggle = app.switches["option.numberRow"]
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
