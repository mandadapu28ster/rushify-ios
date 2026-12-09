import XCTest

/// End-to-end tests run the real app in UI-test mode: it starts against canned responses (Rushify/UITestFixtures), never a server.
class RushifyUITestCase: XCTestCase {
    var app: XCUIApplication!

    /// scenario: "1" signed in, "signedout" fresh install, "expired" every authenticated call answers 401.
    func launch(_ scenario: String = "1") {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["RUSHIFY_UITEST"] = scenario     // UI-test mode also turns UIKit/SwiftUI animations off (RushifyApp)
        app.launch()
    }

    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    func text(_ s: String, contains: Bool = false) -> XCUIElement {
        let p = contains ? NSPredicate(format: "label CONTAINS %@", s) : NSPredicate(format: "label == %@", s)
        return app.staticTexts.matching(p).firstMatch
    }
    @discardableResult func waitFor(_ e: XCUIElement, _ seconds: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        // waitForExistence polls on a ~1 s tick even when the element is already there, so check first.
        if e.exists { return e }
        XCTAssertTrue(e.waitForExistence(timeout: seconds), "Not found: \(e)", file: file, line: line); return e
    }
    func assertText(_ s: String, contains: Bool = false, file: StaticString = #filePath, line: UInt = #line) { waitFor(text(s, contains: contains), file: file, line: line) }
    func assertGone(_ e: XCUIElement, _ seconds: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line) {
        // Poll quickly instead of an XCTNSPredicateExpectation (1 s tick); returns as soon as the element is gone.
        let deadline = Date().addingTimeInterval(seconds)
        while e.exists && Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        XCTAssertFalse(e.exists, "Still visible: \(e)", file: file, line: line)
    }
    func tapTab(_ name: String) { waitFor(app.tabBars.buttons[name]).tap() }
    /// Opens a row in the More tab list.
    func openFromMore(_ title: String) {
        tapTab("More")
        let row = app.staticTexts[title].firstMatch
        if !row.waitForExistence(timeout: 5) { app.swipeUp() }
        waitFor(row).tap()
    }
    func scrollTo(_ e: XCUIElement, maxSwipes: Int = 8) {
        var n = 0
        while !(e.exists && e.isHittable) && n < maxSwipes { app.swipeUp(); n += 1 }
        // "Hittable" can still mean partly under the floating tab bar: scroll the element clear of it.
        let bottom = app.windows.firstMatch.frame.maxY - 150
        var m = 0
        while e.exists && e.frame.maxY > bottom && m < 3 { app.swipeUp(velocity: .slow); m += 1 }
    }
}

extension RushifyUITestCase {
    /// Opens a More row by its identifier (`menu_<dest>`), scrolling it clear of the floating tab bar first.
    func openMore(_ dest: String) {
        tapTab("More")
        let row = el("menu_\(dest)")
        waitFor(row); scrollTo(row); row.tap()
    }

    /// Replaces whatever a text field holds with `text`.
    func replaceText(_ field: XCUIElement, _ text: String) {
        waitFor(field)
        clearOfKeyboard(field)
        field.tap()
        if let current = field.value as? String, !current.isEmpty, current != (field.placeholderValue ?? "") {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        if !text.isEmpty { field.typeText(text) }
    }

    /// Scrolls whatever is in front (a sheet, a list) until the element can be tapped. Unlike `scrollTo` it does not care about the tab bar.
    func scrollIntoView(_ e: XCUIElement, maxSwipes: Int = 8) {
        var n = 0
        while !(e.exists && e.isHittable && !isUnderKeyboard(e)) && n < maxSwipes { app.swipeUp(); n += 1 }
    }

    /// True when the on-screen keyboard overlaps the element (it can still report itself hittable then, and a tap lands on a key or is lost).
    func isUnderKeyboard(_ e: XCUIElement) -> Bool {
        let kb = app.keyboards.firstMatch
        return kb.exists && e.exists && e.frame.maxY > kb.frame.minY
    }

    /// Scrolls a field that sits under the keyboard up into view before it is tapped (longer forms push fields behind it).
    func clearOfKeyboard(_ e: XCUIElement, maxSwipes: Int = 4) {
        var n = 0
        while isUnderKeyboard(e) && n < maxSwipes { app.swipeUp(velocity: .slow); n += 1 }
    }

    /// The accessibility value of an element as text ("1" for an on switch).
    func value(_ id: String) -> String { (el(id).value as? String) ?? "" }
    func label(_ id: String) -> String { el(id).label }
}
