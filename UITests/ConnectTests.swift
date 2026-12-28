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
        while Date().timeIntervalSince(start) < 90, !(shift.exists && (allowed == 2 || Date().timeIntervalSince(start) > 50)) {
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

    /// On the real Lock Screen: the work alarm, the card that iOS adds by itself at that time, and what joins it later.
    @MainActor
    private func checkLiveCards(_ app: XCUIApplication) {
        sleep(3)
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        shows("Work in 30 minutes", within: 130, "alarm")
        let stop = springboard.buttons.matching(NSPredicate(format: "label ==[c] 'Stop'")).firstMatch
        // On the Lock Screen it slides.
        if stop.exists { stop.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.86))) }
        sleep(3)
        print("TIMING still ringing: \(springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Work in 30 minutes'")).firstMatch.exists)")
        wake()
        shows("Work starts in", within: 20, "lock")
        sleep(35)   // Until the hub has the new events.

        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        app.tabBars.buttons["Day"].tap()
        app.scrollViews.firstMatch.swipeDown()   // Syncs.
        XCTAssertTrue(app.staticTexts["Card event"].firstMatch.waitForExistence(timeout: 20), "The new event didn't arrive")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Standup'")).firstMatch.exists, "The hidden event is in the calendar")
        sleep(3)
        wake()
        for part in ["Work starts in", "Card event in", "Later event in"] { shows(part, within: 5, "lock-together") }
        XCTAssertFalse(springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Standup'")).firstMatch.exists, "The hidden event is on the live card")
        XCTAssertFalse(springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Show less'")).firstMatch.exists, "The cards are piled up")
        let cards = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Work starts in'")).count
        print("TIMING places that say Work starts in: \(cards)")
        // iOS redraws the card some time after the event starts. The screen goes dark in between.
        let from = Date()
        let turned = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Card event ends in'")).firstMatch
        while !turned.waitForExistence(timeout: 25), Date().timeIntervalSince(from) < 240 { wake() }
        print("TIMING turned after \(Date().timeIntervalSince(from)) s")
        shows("Card event ends in", within: 5, "lock-started")

        // And him below the shift, once he has something.
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        app.scrollViews.firstMatch.swipeDown()
        sleep(8)
        wake()
        for part in ["Work starts in", "Both free from 18:00"] { shows(part, within: 5, "lock-with-assistant") }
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
            if springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS ' in' OR label CONTAINS ' left' OR label BEGINSWITH 'Tick ' OR label BEGINSWITH 'Both free' OR label CONTAINS ', rings '")).firstMatch.exists { return }
        }
    }

    /// A timer, the tasks and the shopping list, started in the app and used on the Lock Screen, where they share one card.
    @MainActor
    func testHandStartedCards() {
        continueAfterFailure = true
        let app = connected()
        func tapWhenFound(_ element: XCUIElement) {
            for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
            element.tap()
        }

        // Without events, to begin with a card that has one thing on it.
        app.buttons["Calendars and settings"].tap()
        tapWhenFound(app.switches["Events on the live card"].switches.firstMatch)
        app.navigationBars.buttons["Done"].tap()
        sleep(5)

        app.tabBars.buttons["Alarms"].tap()
        tapWhenFound(app.buttons["Laundry 60 min"].firstMatch)
        XCTAssertTrue(app.buttons["Stop"].firstMatch.waitForExistence(timeout: 30), "The timer didn't start")
        wake()
        shows("Laundry", within: 5, "lock-timer")
        lightUp()
        lockButton("+5 min").tap()
        shows("1:04:", within: 30, "lock-timer-more")
        lockButton("Stop").tap()
        XCTAssertTrue(lockButton("Stop").waitForNonExistence(timeout: 30), "The timer's card stays after Stop")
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

        // All at once, with a timer that rings.
        app.tabBars.buttons["Alarms"].tap()
        tapWhenFound(app.buttons["Laundry 60 min"].firstMatch)
        XCTAssertTrue(app.buttons["Stop"].firstMatch.waitForExistence(timeout: 10), "The second timer didn't start")
        wake()
        for part in ["Laundry", "Tick Task", "Tick Bananas"] { shows(part, within: 5, "lock-all") }
        XCTAssertFalse(springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Show less'")).firstMatch.exists, "The cards are piled up")
    }

    /// The card is there twice: also for the Dynamic Island, where it can't be tapped.
    @MainActor
    private func lockButton(_ start: String) -> XCUIElement {
        let found = springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start))
        return (0..<min(found.count, 6)).map { found.element(boundBy: $0) }.first { $0.exists && $0.frame.minY > 200 } ?? found.firstMatch
    }

    @MainActor
    private func tickOnLockScreen(_ start: String, _ picture: String) {
        wake()
        shows(start, within: 5, picture)
        lightUp()
        let row = lockButton(start)
        guard row.exists else { return }
        let name = row.label
        row.tap()
        XCTAssertTrue(springboard.buttons[name].firstMatch.waitForNonExistence(timeout: 40), "Not ticked on the Lock Screen: \(name)")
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

    /// Him: talking, adding what he offers, taking it back, and his answer on the live card.
    @MainActor
    func testTalking() {
        continueAfterFailure = true
        let app = connected()
        func picture(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: "/tmp/lock-\(name).png")) }
        app.tabBars.buttons["Alarms"].tap()
        picture("assistant-bar")
        app.buttons["Laundry 60 min"].firstMatch.tap()   // Something that keeps the live card there.

        app.buttons["Open the assistant"].firstMatch.tap()
        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields["Ask or tell me anything"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "His screen didn't open: \(app.debugDescription)")
        field.tap()
        field.typeText("remind me to call the bank when I am off")
        app.buttons["Send"].firstMatch.tap()
        let add = app.buttons["Add reminder"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 15), "He didn't answer: \(app.debugDescription)")
        add.tap()
        let undo = app.buttons["Undo Add reminder"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "The task wasn't added: \(app.debugDescription)")
        picture("assistant-talk")
        undo.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 10), "Undo didn't work")

        app.buttons["About you"].firstMatch.tap()
        let red = app.buttons["Deep red"].firstMatch
        XCTAssertTrue(red.waitForExistence(timeout: 10), "About you didn't open")
        red.tap()
        sleep(2)
        picture("assistant-about")
        app.buttons["Black"].firstMatch.tap()
        sleep(2)

        wake()
        shows("Both free from 18:00", within: 10, "lock-assistant")
        lightUp()
        lockButton("Find something").tap()
        shows("Perfect Days", within: 20, "lock-assistant-answer")
        lockButton("Add Perfect Days").tap()
        XCTAssertTrue(springboard.buttons["Undo Perfect Days"].firstMatch.waitForExistence(timeout: 15), "The film wasn't added")
        shows("Laundry", within: 5, "lock-assistant-added")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    }

    /// The timer is an ordinary alarm underneath, which has to ring on the second.
    @MainActor
    func testTimerRings() {
        let app = XCUIApplication()
        app.launchArguments = ["-timer", "40"]
        app.launch()
        let allow = springboard.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 10) { allow.tap() }
        let from = Date()
        XCTAssertTrue(springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Test timer'")).firstMatch.waitForExistence(timeout: 100), "It didn't ring")
        print("TIMING the 40 s timer rang after \(Date().timeIntervalSince(from)) s")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: "/tmp/lock-timer-rings.png"))
        let stop = springboard.buttons.matching(NSPredicate(format: "label ==[c] 'Stop'")).firstMatch
        if stop.exists { stop.tap() }
    }

    /// A made-up sound of 50 seconds becomes a ringtone of at most 30.
    @MainActor
    func testRingtone() throws {
        let sound = URL(filePath: "/tmp/Test sound.wav")
        var samples = Data()
        for n in 0..<50 * 8000 {
            let wave: Double = sin(Double(n) * 0.35), swell: Double = abs(sin(Double(n) / 9000))
            let value = Int16(12_000 * wave * swell)
            withUnsafeBytes(of: value.littleEndian) { samples.append(contentsOf: $0) }
        }
        func bytes(_ number: Int, _ count: Int) -> Data { Data((0..<count).map { UInt8(number >> (8 * $0) & 255) }) }
        var head = Data("RIFF".utf8)
        head += bytes(36 + samples.count, 4)
        head += Data("WAVEfmt ".utf8)
        for (number, count) in [(16, 4), (1, 2), (1, 2), (8000, 4), (16_000, 4), (2, 2), (16, 2)] { head += bytes(number, count) }
        head += Data("data".utf8)
        head += bytes(samples.count, 4)
        try (head + samples).write(to: sound)

        let app = XCUIApplication()
        app.launchArguments = ["-tab", "alarms", "-sound", sound.path]
        app.launch()
        let make = app.buttons["Make it"].firstMatch
        XCTAssertTrue(make.waitForExistence(timeout: 20), "The file didn't open: \(app.debugDescription)")
        app.buttons["Listen"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Stop"].firstMatch.waitForExistence(timeout: 10), "It doesn't play")
        app.otherElements["Part of the file"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: "/tmp/lock-ringtone.png"))
        make.tap()
        let share = app.buttons["Set as ringtone"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 20), "It wasn't made: \(app.debugDescription)")
        share.tap()
        sleep(6)
        let offered = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'as ringtone' AND NOT label BEGINSWITH 'Set'")).firstMatch.exists
        print("TIMING Use as Ringtone in the share sheet: \(offered)")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: "/tmp/lock-ringtone-share.png"))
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
