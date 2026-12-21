import XCTest

/// Brings up the real extension the way a person would: adds it in Settings, then switches to it.
@MainActor
enum BluntKeyboard {
    static let app = XCUIApplication()
    private static var aKey: XCUIElement { key("a") }

    static func open(in fieldID: String) throws -> XCUIElement {
        app.launch()
        if try !select(in: fieldID) {
            try addInSettings()
            app.activate()
            guard try select(in: fieldID) else {
                throw SetupError("Blunt is switched on but did not appear\n\(app.debugDescription)")
            }
        }
        let field = field(fieldID)
        try switchLanguage(to: "EN")
        return field
    }

    /// Taps the language key, which goes round EN, FR and EN+FR, until it shows `label`.
    static func switchLanguage(to label: String) throws {
        let next = ["EN": "FR", "FR": "EN+FR", "EN+FR": "EN"]
        for _ in 0..<3 {
            let now = key("language").label
            guard now != label, let after = next[now] else { break }
            key("language").tap()
            guard key("language").wait(for: \.label, toEqual: after, timeout: 5) else { break }
        }
        guard key("language").label == label else { throw SetupError("Blunt did not switch to \(label)") }
    }

    static func key(_ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "key.\(name)").firstMatch
    }

    /// Taps each character's key; " " is the space bar.
    static func type(_ text: String) {
        for ch in text { key(ch == " " ? "space" : String(ch)).tap() }
    }

    /// Swipes through the letters' keys the way a finger does, without lifting.
    static func swipe(_ word: String, seconds: TimeInterval = 0.9) throws {
        var error: NSError?
        guard BluntDrag(path(word).map { NSValue(cgPoint: $0) }, seconds, &error) else {
            throw SetupError("The swipe was not sent: \(error?.localizedDescription ?? "unknown")")
        }
    }

    /// Opens Options, makes the choices and goes back to the keys.
    static func choose(trail: String? = nil, colourway: String? = nil) {
        app.buttons["bar.options"].tap()
        let trails = app.segmentedControls["option.trail"]
        XCTAssertTrue(trails.waitForExistence(timeout: 5))
        if let colourway { app.buttons["option.colourway.\(colourway)"].tap() }
        if let trail {
            trails.buttons[trail].tap()
            XCTAssertTrue(trails.buttons[trail].isSelected, "\(trail) is not chosen")
        }
        app.buttons["tab.keys"].tap()
        XCTAssertTrue(aKey.waitForExistence(timeout: 5))
    }

    /// Screen points through the centres of the letters' keys, about 8 points apart.
    static func path(_ word: String) -> [CGPoint] {
        let stops = word.map { key(String($0)).frame }.map { CGPoint(x: $0.midX, y: $0.midY) }
        var points = [stops[0]]
        for stop in stops.dropFirst() {
            let from = points.last!
            let steps = max(1, Int(hypot(stop.x - from.x, stop.y - from.y) / 8))
            for i in 1...steps {
                let t = CGFloat(i) / CGFloat(steps)
                points.append(CGPoint(x: from.x + (stop.x - from.x) * t, y: from.y + (stop.y - from.y) * t))
            }
        }
        return points
    }

    /// Moves to another field, keeping Blunt up.
    static func focus(_ fieldID: String) {
        field(fieldID).tap()
        XCTAssertTrue(aKey.waitForExistence(timeout: 5))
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

    /// Switches Allow Full Access for Blunt on or off in Settings. iOS restarts the keyboard when it changes.
    static func setFullAccess(_ on: Bool) throws {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.terminate()
        settings.launch()
        try tap(settings.buttons["com.apple.settings.general"], in: settings)
        try tap(settings.staticTexts["Keyboard"], in: settings)
        try tap(settings.cells["KEYBOARDS"], in: settings)
        try tap(settings.staticTexts["Blunt"].firstMatch, in: settings)
        let toggle = settings.switches["Allow Full Access"]
        guard toggle.waitForExistence(timeout: 10) else { throw SetupError("No Full Access switch\n\(settings.debugDescription)") }
        let switched = { XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", on ? "1" : "0"), object: toggle)], timeout: 3) == .completed }
        for _ in 0..<3 where (toggle.value as? String == "1") != on {
            toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
            let allow = settings.alerts.buttons["Allow"]
            if on, allow.waitForExistence(timeout: 5) { allow.tap() }
            _ = switched()
        }
        guard switched() else {
            throw SetupError("Full Access did not switch \(on ? "on" : "off")\n\(settings.debugDescription)")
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
