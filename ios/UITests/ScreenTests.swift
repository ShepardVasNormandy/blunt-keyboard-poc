import XCTest

/// Not a check of behaviour: a screenshot of every screen, to look at. Run with the simulator in dark mode for dark.
@MainActor
final class ScreenTests: XCTestCase {
    private func key(_ name: String) -> XCUIElement { BluntKeyboard.key(name) }

    func testEveryScreen() throws {
        continueAfterFailure = false
        let app = BluntKeyboard.app
        _ = try BluntKeyboard.open(in: "field.notes")
        shoot("keys")

        try BluntKeyboard.swipe("keyboard", seconds: 1.4)
        shoot("swipe")

        key("numbers").tap()
        shoot("numbers")
        key("letters").tap()

        key("language").tap()
        XCTAssertTrue(key("language").wait(for: \.label, toEqual: "FR", timeout: 5))
        shoot("french")
        key("language").tap()

        app.buttons["suggestion.1"].press(forDuration: 1)
        XCTAssertTrue(app.buttons["sheet.cancel"].waitForExistence(timeout: 5))
        shoot("block")
        app.buttons["sheet.cancel"].tap()

        app.buttons["status.options"].tap()
        XCTAssertTrue(app.switches["option.numberRow"].waitForExistence(timeout: 5))
        shoot("options")
        app.buttons["option.colourway.laser"].tap()
        shoot("options-laser")
        app.buttons["tab.keys"].tap()
        shoot("keys-laser")
        app.buttons["status.options"].tap()
        app.buttons["option.colourway.stock"].tap()
        app.buttons["tab.memory"].tap()
        XCTAssertTrue(app.buttons["memory.erase"].waitForExistence(timeout: 5))
        shoot("memory")
        app.buttons["tab.keys"].tap()
        XCTAssertTrue(key("a").waitForExistence(timeout: 5))
    }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
