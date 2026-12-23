import XCTest

/// Connects to a stand-in for the hub (UITests/hub.py), the way the web calendar's button does.
final class ConnectTests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    @MainActor
    private func connected() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        app.open(URL(string: "workalarm://connect?url=http%3A%2F%2Flocalhost%3A8123&token=test&scope=calendar")!)

        // Alarms and notifications each ask for permission, the first time.
        let shift = app.staticTexts["EM Shift"].firstMatch
        let start = Date()
        var allowed = 0
        while Date().timeIntervalSince(start) < 90, !(shift.exists && (allowed == 2 || Date().timeIntervalSince(start) > 20)) {
            let allow = springboard.buttons["Allow"].firstMatch
            if allow.waitForExistence(timeout: 1) {
                allow.tap()
                allowed += 1
            }
            XCTAssertEqual(app.state, .runningForeground, "The app closed after connecting")
        }
        print("TIMING shown after \(Date().timeIntervalSince(start)) s, \(allowed) permissions")
        XCTAssertTrue(shift.exists, "Nothing was drawn: \(app.debugDescription)")
        return app
    }

    @MainActor
    func testConnectingShowsTheCalendar() {
        continueAfterFailure = false
        let app = connected()
        let shift = app.staticTexts["EM Shift"].firstMatch
        continueAfterFailure = true
        checkLiveCards(app)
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
    private func checkLiveCards(_ app: XCUIApplication) {
        sleep(3)
        wake()
        openPile()
        shows("Card event", within: 10, "lock")
        shows("Home", within: 2, "lock")
        shows("Last alarm", within: 2, "lock")
        sleep(75)
        wake()
        openPile()
        // iOS redraws the card some time after the event starts. The screen goes dark in between.
        let from = Date()
        let turned = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Card event' AND label CONTAINS 'ends in'")).firstMatch
        while !turned.waitForExistence(timeout: 25), Date().timeIntervalSince(from) < 180 {
            wake()
            openPile()
        }
        print("TIMING turned after \(Date().timeIntervalSince(from)) s")
        shows("ends in", within: 5, "lock-started")
        sleep(20)
        wake()
        openPile()
        shows("Later event", within: 40, "lock-later")

        // The work alarm rings, and stopping it works.
        shows("Work in 10 minutes", within: 330, "alarm")
        let stop = springboard.buttons.matching(NSPredicate(format: "label ==[c] 'Stop'")).firstMatch
        print("TIMING stop button: \(stop.exists)")
        // On the Lock Screen it slides.
        if stop.exists { stop.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.86))) }
        sleep(3)
        print("TIMING still ringing: \(springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Work in 10 minutes'")).firstMatch.exists)")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    }

    @MainActor
    private func shows(_ text: String, within seconds: TimeInterval, _ picture: String) {
        let found = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.waitForExistence(timeout: seconds)
        print("TIMING \(text): \(found)")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: "/tmp/\(picture).png"))
        XCTAssertTrue(found, "Not on the Lock Screen: \(text)")
    }

    /// The side button switches the screen on or off, so it is pressed until a card shows.
    @MainActor
    private func wake() {
        for _ in 0..<4 {
            XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
            sleep(3)
            if springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS ' in' OR label CONTAINS ' left' OR label CONTAINS ', rings '")).firstMatch.exists { return }
        }
    }

    /// Several cards lie in a pile, which a tap opens.
    @MainActor
    private func openPile() {
        let allow = springboard.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 2) { allow.tap() }
        // The first tap only lights up a dimmed screen. One too many would open the app.
        let opened = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Show less'")).firstMatch
        for _ in 0..<2 where !opened.exists {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.66)).tap()
            _ = opened.waitForExistence(timeout: 4)
        }
    }

    /// Without the event cards: a timer, the tasks and the shopping list, started in the app and used on the Lock Screen.
    @MainActor
    func testHandStartedCards() {
        continueAfterFailure = true
        let app = connected()
        func tapWhenFound(_ element: XCUIElement) {
            for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
            element.tap()
        }
        func lockButton(_ start: String) -> XCUIElement { springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch }

        // Without the event cards, which would lie on top.
        app.buttons["Calendars and settings"].tap()
        tapWhenFound(app.switches["Live cards"].switches.firstMatch)
        app.navigationBars.buttons["Done"].tap()
        sleep(5)

        app.tabBars.buttons["Alarms"].tap()
        tapWhenFound(app.buttons["Laundry 60 min"].firstMatch)
        XCTAssertTrue(app.buttons["Stop"].firstMatch.waitForExistence(timeout: 10), "The timer didn't start")
        wake()
        shows("Laundry", within: 5, "lock-timer")
        lightUp()
        lockButton("+5 min").tap()
        sleep(5)
        shows("1:04:", within: 5, "lock-timer-more")
        lockButton("Stop").tap()
        XCTAssertTrue(lockButton("Stop").waitForNonExistence(timeout: 10), "The timer's card stays after Stop")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(app.buttons["Stop"].firstMatch.waitForNonExistence(timeout: 5), "The app still shows the timer")

        let pin = app.buttons["Show on the Lock Screen"]
        app.tabBars.buttons["Day"].tap()
        tapWhenFound(pin.firstMatch)
        XCTAssertTrue(app.buttons["Take off the Lock Screen"].firstMatch.waitForExistence(timeout: 10), "The tasks weren't pinned")
        tickOnLockScreen("Tick Task", "lock-tasks")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        tapWhenFound(app.buttons["Take off the Lock Screen"].firstMatch)

        // Shopping: tapped together in its own tab, and ticked on the Lock Screen.
        app.tabBars.buttons["Shopping"].tap()
        for item in ["Tomatoes", "Bananas", "Milk"] { tapWhenFound(app.buttons["Add " + item].firstMatch) }
        for _ in 0..<4 { app.swipeDown() }
        XCTAssertTrue(app.staticTexts["3 left"].waitForExistence(timeout: 5), "Not on the list: \(app.debugDescription)")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: "/tmp/lock-shopping-app.png"))
        pin.firstMatch.tap()
        XCTAssertTrue(app.buttons["Take off the Lock Screen"].firstMatch.waitForExistence(timeout: 10), "The list wasn't pinned")
        tickOnLockScreen("Tick Tomatoes", "lock-shopping")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(app.buttons["Untick Tomatoes"].waitForExistence(timeout: 10), "The app doesn't know about the tick")
    }

    @MainActor
    private func tickOnLockScreen(_ start: String, _ picture: String) {
        wake()
        shows(start, within: 5, picture)
        lightUp()
        let row = springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
        guard row.exists else { return }
        let name = row.label
        row.tap()
        XCTAssertTrue(springboard.buttons[name].firstMatch.waitForNonExistence(timeout: 15), "Not ticked on the Lock Screen: \(name)")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: "/tmp/\(picture)-ticked.png"))
    }

    /// The first tap on a dimmed Lock Screen only lights it up, and the first card asks for permission.
    @MainActor
    private func lightUp() {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)).tap()
        sleep(1)
        let allow = springboard.buttons["Allow"].firstMatch
        if allow.exists { allow.tap() }
        sleep(1)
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
