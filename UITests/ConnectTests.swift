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

        continueAfterFailure = true
        checkLiveCards(app, springboard)
        continueAfterFailure = false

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

    /// On the real Lock Screen: a card that is due at once, its turn at the start of the event, and one that iOS adds later by itself.
    @MainActor
    private func checkLiveCards(_ app: XCUIApplication, _ springboard: XCUIApplication) {
        func shows(_ text: String, within seconds: TimeInterval, _ picture: String) {
            let found = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.waitForExistence(timeout: seconds)
            print("TIMING \(text): \(found)")
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: "/tmp/\(picture).png"))
            XCTAssertTrue(found, "Not on the Lock Screen: \(text)")
        }
        let lock = NSSelectorFromString("pressLockButton")
        /// The button switches the screen on or off, so it is pressed until a card shows.
        func wake() {
            for _ in 0..<4 {
                XCUIDevice.shared.perform(lock)
                sleep(3)
                if springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS ' in' OR label CONTAINS 'left'")).firstMatch.exists { return }
            }
        }
        sleep(3)
        wake()
        shows("Card event in", within: 10, "lock")
        let allow = springboard.buttons["Allow"].firstMatch
        if allow.exists { allow.tap() }
        sleep(75)
        wake()
        // iOS redraws the card some time after the event starts. The screen goes dark in between.
        let from = Date()
        let turned = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Card event, ends in'")).firstMatch
        while !turned.waitForExistence(timeout: 25), Date().timeIntervalSince(from) < 180 { wake() }
        print("TIMING turned after \(Date().timeIntervalSince(from)) s")
        shows("Card event, ends in", within: 5, "lock-started")
        sleep(20)
        wake()
        shows("Later event in", within: 40, "lock-later")

        // The work alarm rings, and stopping it works.
        shows("Work in 10 minutes", within: 330, "alarm")
        let stop = springboard.buttons.matching(NSPredicate(format: "label ==[c] 'Stop'")).firstMatch
        print("TIMING stop button: \(stop.exists)")
        if stop.exists { stop.tap() } else { XCUIDevice.shared.perform(lock) }
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))

        // Cards started by hand.
        func tapWhenFound(_ element: XCUIElement) {
            for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
            element.tap()
        }
        app.tabBars.buttons["Alarms"].tap()
        tapWhenFound(app.buttons["Laundry 60 min"].firstMatch)
        app.tabBars.buttons["Day"].tap()
        tapWhenFound(app.buttons["Show on the Lock Screen"].firstMatch)
        XCTAssertTrue(app.buttons["Take off the Lock Screen"].firstMatch.waitForExistence(timeout: 10), "The tasks weren't pinned")
        wake()
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        // Several cards lie in a pile, which a tap or a swipe opens.
        let coordinate = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        coordinate.press(forDuration: 0.05, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        sleep(2)
        print("TIMING on the Lock Screen: \(springboard.descendants(matching: .any).allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }.prefix(80))")
        shows("Laundry", within: 10, "lock-timer")
        shows("Due today", within: 10, "lock-tasks")
        let row = springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tick Task'")).firstMatch
        print("TIMING task row: \(row.exists)")
        if row.exists {
            let name = row.label
            row.tap()
            XCTAssertTrue(springboard.buttons[name].firstMatch.waitForNonExistence(timeout: 15), "The task wasn't ticked off on the Lock Screen")
        }
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        // Shopping: the list opens and ticks.
        tapWhenFound(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Shopping'")).firstMatch)
        XCTAssertTrue(app.buttons["Grocery 0"].waitForExistence(timeout: 10), "No shopping list")
        app.buttons["Grocery 0"].tap()
        app.navigationBars.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["7 to get"].waitForExistence(timeout: 10), "The grocery wasn't ticked")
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
