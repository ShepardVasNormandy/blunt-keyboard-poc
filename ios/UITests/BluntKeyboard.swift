import XCTest

/// Brings up the real extension the way a person would: adds it in Settings, then switches to it.
@MainActor
enum BluntKeyboard {
    static let app = XCUIApplication()
    private static let aKey = app.buttons["key.a"]

    static func open(in fieldID: String) throws -> XCUIElement {
        app.launch()
        if try !select(in: fieldID) {
            try addInSettings()
            app.activate()
            guard try select(in: fieldID) else {
                throw SetupError("Blunt is switched on but did not appear\n\(app.debugDescription)")
            }
        }
        return field(fieldID)
    }

    private static func field(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private static func select(in fieldID: String) throws -> Bool {
        let field = field(fieldID)
        guard field.waitForExistence(timeout: 20) else { throw SetupError("No field \(fieldID)") }
        field.tap()
        let next = app.buttons["Next keyboard"]
        for _ in 0..<5 {
            if aKey.waitForExistence(timeout: 5) { return true }
            guard next.exists else { return false }
            next.tap()
        }
        return aKey.waitForExistence(timeout: 15)
    }

    private static func addInSettings() throws {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.terminate()
        settings.launch()
        try tap(settings.buttons["com.apple.settings.general"], in: settings)
        try tap(settings.staticTexts["Keyboard"], in: settings)
        try tap(settings.cells["KEYBOARDS"], in: settings)
        let blunt = settings.staticTexts["Blunt"].firstMatch
        let add = settings.cells.matching(NSPredicate(format: "label BEGINSWITH 'Add New Keyboard'")).firstMatch
        if !blunt.waitForExistence(timeout: 3) {
            try tap(add, in: settings)
            try tap(blunt, in: settings)
            guard add.waitForExistence(timeout: 10), blunt.waitForExistence(timeout: 10) else {
                throw SetupError("Settings did not add Blunt\n\(settings.debugDescription)")
            }
        }
        settings.terminate()
    }

    private static func tap(_ element: XCUIElement, in settings: XCUIApplication) throws {
        _ = element.waitForExistence(timeout: 10)
        for _ in 0..<6 where !(element.exists && element.isHittable) { settings.swipeUp() }
        guard element.exists, element.isHittable else {
            throw SetupError("Settings has no \(element)\n\(settings.debugDescription)")
        }
        element.tap()
    }
}

struct SetupError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
