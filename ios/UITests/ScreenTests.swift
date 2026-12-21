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

        BluntKeyboard.type("teh")
        XCTAssertTrue(app.buttons["suggestion.1"].wait(for: \.isSelected, toEqual: true, timeout: 3))
        shoot("primary")
        key("space").tap()
        XCTAssertTrue(app.buttons["bar.undo"].waitForExistence(timeout: 3))
        shoot("message-undo")

        try BluntKeyboard.swipe("keyboard", seconds: 1.4)
        shoot("swipe")

        key("numbers").tap()
        shoot("numbers")
        key("letters").tap()

        app.buttons["suggestion.1"].press(forDuration: 1)
        XCTAssertTrue(app.buttons["sheet.cancel"].waitForExistence(timeout: 5))
        shoot("block")
        app.buttons["sheet.cancel"].tap()

        app.buttons["bar.options"].tap()
        XCTAssertTrue(app.switches["option.numberRow"].waitForExistence(timeout: 5))
        shoot("options")
        let haptics = app.switches["option.haptics"]
        let memoryTab = app.buttons["tab.memory"].frame
        let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: memoryTab.midX, dy: memoryTab.maxY + 200))
        for _ in 0..<12 where !(haptics.isHittable && haptics.frame.maxY < memoryTab.maxY + 200) {
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -60)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        shoot("options-haptics")
        app.buttons["tab.memory"].tap()
        XCTAssertTrue(app.buttons["memory.erase"].waitForExistence(timeout: 5))
        shoot("memory")
        app.buttons["tab.keys"].tap()
        XCTAssertTrue(key("a").waitForExistence(timeout: 5))
    }

    /// Each colourway in English and French, and in an email and a web address field.
    func testColourways() throws {
        continueAfterFailure = false
        _ = try BluntKeyboard.open(in: "field.notes")
        for colourway in ["system", "carbon", "laser"] {
            BluntKeyboard.choose(colourway: colourway)
            shoot("\(colourway)-english")
            key("language").tap()
            XCTAssertTrue(key("language").wait(for: \.label, toEqual: "FR", timeout: 5))
            shoot("\(colourway)-french")
            try BluntKeyboard.switchLanguage(to: "EN+FR")
            shoot("\(colourway)-bilingual")
            try BluntKeyboard.switchLanguage(to: "EN")
            for field in ["email", "url"] {
                BluntKeyboard.focus("field.\(field)")
                shoot("\(colourway)-\(field)")
            }
            BluntKeyboard.focus("field.notes")
        }
        BluntKeyboard.choose(colourway: "system")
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
