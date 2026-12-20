import XCTest

@MainActor
final class KeyboardTests: XCTestCase {
    func testKeysEditTheAppsText() throws {
        continueAfterFailure = false
        let app = BluntKeyboard.app
        let field = try BluntKeyboard.open(in: "field.normal")
        XCTAssertLessThan(field.frame.maxY, app.buttons["key.a"].frame.minY, "The keyboard hides the field")

        app.buttons["key.a"].tap()
        app.buttons["key.a"].tap()
        expect(field, toRead: "aa")

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "keyboard"
        shot.lifetime = .keepAlways
        add(shot)

        app.buttons["key.delete"].tap()
        expect(field, toRead: "a")
    }

    private func expect(_ field: XCUIElement, toRead text: String) {
        let arrived = expectation(for: NSPredicate(format: "value == %@", text), evaluatedWith: field)
        wait(for: [arrived], timeout: 10)
    }
}
