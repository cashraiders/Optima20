import XCTest

final class BridgeInteractionTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchEnvironment["WAKE_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    func testInspectRehearseAndPost() {
        tap("Skip guide", timeout: 45)
        let model = app.descendants(matching: .any)["bridge.ship"].firstMatch
        XCTAssertTrue(model.waitForExistence(timeout: 10), app.debugDescription)
        capture("Bridge")
        XCTAssertEqual(model.value as? String, "All decks")
        let start = model.coordinate(withNormalizedOffset: .init(dx: 0.62, dy: 0.52))
        start.press(forDuration: 0.15, thenDragTo: start.withOffset(.init(dx: -84, dy: 8)),
                    withVelocity: XCUIGestureVelocity(rawValue: 110), thenHoldForDuration: 0.16)
        let cameraMoved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS 'view angle'"), object: model)
        XCTAssertEqual(XCTWaiter.wait(for: [cameraMoved], timeout: 10), .completed, model.debugDescription)
        capture("Orbit")
        tap("ship.reset")
        XCTAssertEqual(model.value as? String, "All decks")
        tap("ship.pools")
        tap("ship.crew.plus")
        capture("Pool-preview")
        tap("ship.cancel")
        tap("ship.pools")
        XCTAssertTrue(app.staticTexts["4"].exists, app.debugDescription)
        tap("ship.crew.plus")
        tap("ship.funds.plus")
        tap("ship.commit")
        XCTAssertTrue(app.staticTexts["26/28"].waitForExistence(timeout: 5))
        capture("Posted")
        tap("bridge.incident")
        let response = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'incident.response.'")).firstMatch
        XCTAssertTrue(response.waitForExistence(timeout: 6))
        capture("Incident")
        response.tap()
        tap("Return to voyage")
        tap("bridge.close")
        app.alerts.buttons["Close day"].tap()
        XCTAssertTrue(app.staticTexts["$24,950"].waitForExistence(timeout: 6))
        capture("Day-two")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.staticTexts["$24,950"].waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["$24,950"].waitForExistence(timeout: 35))
        XCTAssertTrue(app.staticTexts["26/28"].exists)
        XCTAssertFalse(app.buttons["Skip guide"].exists)
    }

    func testGuideSelectsDeckAndPlanningLabAppliesOneEdit() {
        tap("briefing.next", timeout: 45)
        capture("Guide-choose")
        tap("guide.cabins")
        tap("briefing.next")
        capture("Guide-call")
        tap("briefing.next")
        XCTAssertTrue(app.buttons["ship.cancel"].waitForExistence(timeout: 6))
        tap("ship.cancel")
        tap("bridge.planner")
        tap("lab.option.Recommended")
        capture("Planning-lab")
        tap("lab.apply")
        tap("lab.undo")
        let receipt = app.staticTexts["lab.receipt"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 6))
        XCTAssertTrue(receipt.label.contains("restored"))
        XCTAssertTrue(app.buttons["Redo allocation edit"].exists)
        capture("Lab-restored")
    }

    func testTouchModelThenReset() {
        tap("Skip guide", timeout: 45)
        let model = app.descendants(matching: .any)["bridge.ship"].firstMatch
        XCTAssertTrue(model.waitForExistence(timeout: 8))
        model.coordinate(withNormalizedOffset: .init(dx: 0.47, dy: 0.55)).tap()
        XCTAssertTrue(app.buttons["ship.cancel"].waitForExistence(timeout: 6), app.debugDescription)
        capture("Geometry-focus")
        tap("ship.reset")
        XCTAssertTrue(app.buttons["bridge.incident"].waitForExistence(timeout: 5))
    }

    private func tap(_ id: String, timeout: TimeInterval = 2, file: StaticString = #filePath, line: UInt = #line) {
        let control = app.buttons[id]
        if !control.exists { _ = control.waitForExistence(timeout: timeout) }
        for _ in 0..<8 {
            if control.exists && control.isHittable { control.tap(); return }
            let start = app.coordinate(withNormalizedOffset: .init(dx: 0.035, dy: 0.76))
            start.press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.035, dy: 0.37)))
        }
        XCTFail("Could not operate \(id): \(app.debugDescription)", file: file, line: line)
    }

    private func capture(_ name: String) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.55))
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
