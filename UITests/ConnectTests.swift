import XCTest

/// Connects to a stand-in for the hub (UITests/hub.py), the way the web calendar's button does.
final class ConnectTests: XCTestCase {
    @MainActor
    func testConnectingShowsTheCalendar() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.open(URL(string: "workalarm://connect?url=http%3A%2F%2Flocalhost%3A8123&token=test&scope=calendar")!)

        // Alarms and notifications each ask for permission.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let shift = app.staticTexts["EM Shift"].firstMatch
        let start = Date()
        var allowed = 0
        while Date().timeIntervalSince(start) < 90, !(shift.exists && allowed == 2) {
            let allow = springboard.buttons["Allow"].firstMatch
            if allow.waitForExistence(timeout: 1) {
                allow.tap()
                allowed += 1
            }
            XCTAssertEqual(app.state, .runningForeground, "The app closed after connecting")
        }
        print("TIMING shown after \(Date().timeIntervalSince(start)) s, \(allowed) permissions")
        XCTAssertTrue(shift.exists, "Nothing was drawn: \(app.debugDescription)")

        // The live card of an event that starts in 40 minutes, on the real Lock Screen.
        sleep(5)
        let lock = NSSelectorFromString("pressLockButton")
        XCUIDevice.shared.perform(lock)
        sleep(2)
        XCUIDevice.shared.perform(lock)
        let card = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Card event'")).firstMatch
        let shown = card.waitForExistence(timeout: 10)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: "/tmp/lock.png"))
        print("TIMING live card shown: \(shown)")
        app.activate()
        XCTAssertTrue(shown, "No live card: \(springboard.debugDescription)")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))

        for tab in ["Week", "Month", "Alarms", "Day"] {
            let from = Date()
            app.tabBars.buttons[tab].tap()
            XCTAssertTrue(app.scrollViews.firstMatch.waitForExistence(timeout: 10))
            XCTAssertEqual(app.state, .runningForeground, "The app closed on \(tab)")
            print("TIMING \(tab) \(Date().timeIntervalSince(from)) s")
        }
        app.terminate()
        app.launch()
        XCTAssertTrue(shift.waitForExistence(timeout: 20), "The saved copy isn't shown after reopening")
        sleep(5)
        XCTAssertEqual(app.state, .runningForeground, "The app closed after reopening")
    }

    /// Runs after the test above, which leaves the app connected.
    @MainActor
    func testWidgetsReadTheHubThemselves() {
        let app = XCUIApplication()
        app.launchArguments = ["-noGroup", "-tab", "widgetSource"]
        app.launch()
        XCTAssertTrue(app.staticTexts["EM Shift"].firstMatch.waitForExistence(timeout: 20), "No data: \(app.debugDescription)")

        app.launchArguments = ["-noGroup", "-tab", "front"]
        app.launch()
        XCTAssertTrue(app.staticTexts["6h 41m"].firstMatch.waitForExistence(timeout: 20), "No front page: \(app.debugDescription)")
        XCTAssertTrue(app.staticTexts["14°"].firstMatch.exists, "No weather: \(app.debugDescription)")
    }
}
