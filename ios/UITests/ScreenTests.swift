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
        app.buttons["option.colourway.system"].tap()
        app.buttons["tab.memory"].tap()
        XCTAssertTrue(app.buttons["memory.erase"].waitForExistence(timeout: 5))
        shoot("memory")
        app.buttons["tab.keys"].tap()
        XCTAssertTrue(key("a").waitForExistence(timeout: 5))
    }

    /// Each trail on three colourways. XCTest delivers a drag in one burst, so each swipe waits for a screen recording to catch the fade.
    func testTrails() throws {
        continueAfterFailure = false
        _ = try BluntKeyboard.open(in: "field.notes")
        for colourway in ["system", "carbon", "laser"] {
            for trail in ["Plain", "Rainbow", "Sparkly"] {
                BluntKeyboard.choose(trail: trail, colourway: colourway)
                try XCTContext.runActivity(named: "swipe \(colourway) \(trail.lowercased())") { _ in
                    try BluntKeyboard.swipe("keyboard", seconds: 1.4)
                    RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.5))
                }
            }
        }
        BluntKeyboard.choose(trail: "Plain", colourway: "system")
    }

    /// Blunt, then the system keyboard, in the same fields, to compare proportions.
    func testBesideTheSystemKeyboard() throws {
        continueAfterFailure = false
        let app = BluntKeyboard.app
        for field in ["normal", "email", "url"] {
            _ = try BluntKeyboard.open(in: "field.\(field)")
            shoot("beside-\(field)-blunt")
            let next = app.buttons["Next keyboard"]
            for _ in 0..<5 where key("a").exists {
                next.tap()
                _ = app.keys["a"].waitForExistence(timeout: 3)
            }
            XCTAssertFalse(key("a").exists, "The system keyboard did not come up")
            shoot("beside-\(field)-system")
            app.terminate()
        }
    }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
