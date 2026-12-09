import XCTest

/// More > Signed-in devices, against the in-memory device list of UI-test mode (Rushify/Testing/DeviceFixtureStore.swift).
final class DevicesUITests: RushifyUITestCase {
    private func openDevices(_ scenario: String = "1") { launch(scenario); openMore("devices") }

    func testRowInMoreOpensTheScreenAndListsThisDeviceFirst() {
        launch(); tapTab("More")
        let row = el("menu_devices"); waitFor(row); scrollTo(row)
        assertText("Phones signed in to your account; sign one out")
        row.tap()
        waitFor(el("devices_list"))
        XCTAssertFalse(app.tabBars.firstMatch.isHittable, "pushed screens hide the tab bar")
        XCTAssertEqual(label("device_name_fam-this"), "Test iPhone"); XCTAssertEqual(label("device_name_fam-pixel"), "Pixel 8")
        XCTAssertTrue(el("device_this_fam-this").exists, "this device is marked")
        XCTAssertFalse(el("device_this_fam-pixel").exists, "the other device is not")
        XCTAssertLessThan(el("device_row_fam-this").frame.minY, el("device_row_fam-pixel").frame.minY, "this device is listed first")
        XCTAssertEqual(label("device_revoke_fam-this"), "Sign out of this device"); XCTAssertEqual(label("device_revoke_fam-pixel"), "Sign out this device")
        app.navigationBars.buttons.firstMatch.tap(); waitFor(el("menu_devices"))
    }

    func testRevokingAnotherDeviceAsksFirstAndRemovesIt() {
        openDevices(); waitFor(el("devices_list"))
        el("device_revoke_fam-pixel").tap()
        let alert = waitFor(app.alerts.firstMatch); XCTAssertTrue(alert.staticTexts["Sign out \"Pixel 8\"?"].exists)
        alert.buttons["Cancel"].tap(); assertGone(app.alerts.firstMatch)
        XCTAssertTrue(el("device_row_fam-pixel").exists, "cancelling revokes nothing")
        el("device_revoke_fam-pixel").tap()
        waitFor(app.alerts.firstMatch).buttons["Sign out"].tap()
        assertGone(el("device_row_fam-pixel"), 8)
        XCTAssertTrue(el("device_this_fam-this").exists, "this device stays listed")
    }

    func testRevokingThisDeviceSignsYouOut() {
        openDevices(); waitFor(el("devices_list"))
        el("device_revoke_fam-this").tap()
        let alert = waitFor(app.alerts.firstMatch); XCTAssertTrue(alert.staticTexts["Sign out of this device?"].exists)
        alert.buttons["Cancel"].tap(); assertGone(app.alerts.firstMatch)
        XCTAssertTrue(el("device_row_fam-this").exists)
        el("device_revoke_fam-this").tap()
        waitFor(app.alerts.firstMatch).buttons["Sign out"].tap()
        waitFor(el("username"), 15); XCTAssertFalse(el("net_worth").exists)
    }

    func testOnlyThisDeviceListed() {
        openDevices("devices_single"); waitFor(el("devices_list"))
        XCTAssertTrue(el("device_this_fam-this").exists); XCTAssertFalse(el("device_row_fam-pixel").exists)
    }

    func testEmptyList() {
        openDevices("devices_empty"); waitFor(el("devices_empty")); assertText("No other devices")
        XCTAssertFalse(el("device_row_fam-this").exists)
    }

    func testLoadFailureShowsTheMessageAndRetry() {
        openDevices("devices_error"); waitFor(el("devices_error")); assertText("Device service unavailable")
        waitFor(app.buttons["Try again"]).tap(); waitFor(el("devices_error"))
    }

    func testRevokingADeviceThatIsAlreadyGoneExplainsAndRemovesIt() {
        openDevices("devices_gone"); waitFor(el("devices_list"))
        el("device_revoke_fam-pixel").tap(); waitFor(app.alerts.firstMatch).buttons["Sign out"].tap()
        waitFor(el("devices_message")); XCTAssertEqual(label("devices_message"), "That device was already signed out.")
        assertGone(el("device_row_fam-pixel"))
    }
}
