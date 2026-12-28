import XCTest

/// Uses the app and its live card with a stand-in for the box (box.py).
final class AssistantTests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func picture(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(filePath: "/tmp/assistant-\(name).png")) }

    @MainActor
    func testTalkAndLiveCard() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Connect to your box"].waitForExistence(timeout: 20), "It doesn't ask to be connected")
        picture("connect")
        app.open(URL(string: "boxassistant://connect?url=http%3A%2F%2Flocalhost%3A8124&token=test&scope=assistant")!)
        XCTAssertTrue(app.staticTexts["Both free from 18:00"].waitForExistence(timeout: 20), "Not connected: \(app.debugDescription)")

        // An ordinary question, with the answer on the Lock Screen.
        say("how long do I boil an egg?", app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Six minutes for a soft'")).firstMatch.waitForExistence(timeout: 15), "No answer")
        picture("talk")
        wake()
        shows("Six minutes soft", within: 10, "lock-reply")
        XCTAssertTrue(lock("Talk").exists, "No Talk on the live card")
        lightUp()

        // He puts something on the card because he was asked to.
        reopen(app)
        say("count down to my train", app)
        XCTAssertTrue(app.staticTexts["It is on your live card."].waitForExistence(timeout: 15), "No second answer")
        wake()
        shows("Train, ", within: 10, "lock-countdown")

        // A button under an answer, on the Lock Screen.
        reopen(app)
        say("remind me of the bank", app)
        XCTAssertTrue(app.buttons["Add reminder"].firstMatch.waitForExistence(timeout: 15), "No button")
        wake()
        shows("I can add it for today.", within: 10, "lock-button")
        lightUp()
        picture("lock-button-lit")
        lock("Add reminder").tap()
        XCTAssertTrue(springboard.buttons["Undo"].firstMatch.waitForExistence(timeout: 15), "Not added from the live card")
        picture("lock-added")
        reopen(app)
        let undo = app.buttons["Undo Add reminder"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "The app doesn't know it was added")
        undo.tap()
        XCTAssertTrue(app.buttons["Add reminder"].firstMatch.waitForExistence(timeout: 10), "Undo didn't work")

        // A new conversation leaves room for what he chose.
        app.buttons["New conversation"].tap()
        app.buttons["Start a new one"].firstMatch.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 5) && app.buttons["New conversation"].waitForNonExistence(timeout: 10), "The conversation is still there")
        wake()
        shows("Both free from 18:00", within: 10, "lock-things")
        lightUp()
        lock("Done").tap()
        XCTAssertTrue(lock("Find something").waitForExistence(timeout: 20), "The countdown is still there")
        lock("Find something").tap()
        shows("Perfect Days", within: 20, "lock-found")
        lock("Add Perfect Days").tap()
        XCTAssertTrue(springboard.buttons["Undo Perfect Days"].firstMatch.waitForExistence(timeout: 15), "The film wasn't added")

        // Talk opens the app, listening. The simulator then asks for permission.
        lock("Talk").tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "Talk didn't open the app")
        let asks = springboard.alerts.firstMatch.waitForExistence(timeout: 10)
        picture("listening")
        XCTAssertTrue(asks || app.buttons["Stop listening"].exists, "It isn't listening")
        if asks { springboard.alerts.buttons.element(boundBy: 0).tap() }

        app.buttons["About you"].firstMatch.tap()
        let red = app.buttons["Deep red"].firstMatch
        XCTAssertTrue(red.waitForExistence(timeout: 10), "About you didn't open")
        red.tap()
        sleep(2)
        picture("about")
        wake()
        shows("Perfect Days", within: 10, "lock-red")
    }

    @MainActor
    private func say(_ text: String, _ app: XCUIApplication) {
        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields["Ask or tell me anything"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "Nowhere to type: \(app.debugDescription)")
        field.tap()
        field.typeText(text)
        app.buttons["Send"].firstMatch.tap()
    }

    @MainActor
    private func reopen(_ app: XCUIApplication) {
        let from = Date()
        app.activate()
        print("TIMING back in the app after \(Date().timeIntervalSince(from)) s")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
    }

    @MainActor
    private func lock(_ label: String) -> XCUIElement {
        // Also there for the Dynamic Island, where it can't be tapped.
        let found = springboard.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label))
        return (0..<min(found.count, 8)).map { found.element(boundBy: $0) }.first { $0.exists && $0.frame.minY > 200 } ?? found.firstMatch
    }

    @MainActor
    private func shows(_ text: String, within seconds: TimeInterval, _ name: String) {
        let found = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.waitForExistence(timeout: seconds)
        picture(name)
        XCTAssertTrue(found, "Not on the Lock Screen: \(text)")
    }

    /// The side button switches the screen on or off, so it is pressed until the card shows.
    @MainActor
    private func wake() {
        for _ in 0..<4 {
            XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
            sleep(3)
            if springboard.descendants(matching: .any).matching(NSPredicate(format: "label == 'Talk' OR label == 'Looking'")).firstMatch.exists { return }
        }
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
}
