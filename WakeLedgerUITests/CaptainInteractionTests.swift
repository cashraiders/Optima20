import XCTest

/// Each run is isolated in the app's test directory. Keep the same launch key for the reopen.
final class CaptainInteractionTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchEnvironment["WAKE_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["Skip guide"].waitForExistence(timeout: 80))
        app.buttons["Skip guide"].tap()
        tap("bridge.operations")
    }

    func testBundleReversibleTwelveOrdersAndNewspaperAfterClose() throws {
        tap("dispatch.bundle")
        let cap = app.steppers["bundle.budget"]
        XCTAssertTrue(cap.waitForExistence(timeout: 10))
        for _ in 0..<4 { cap.buttons.element(boundBy: 1).tap() }
        capture("Service bundle")
        tap("bundle.All desks")
        let review = app.buttons["bundle.review"]
        XCTAssertTrue(review.isEnabled)
        tap("bundle.outlook")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Day 1'")).firstMatch.waitForExistence(timeout: 20))
        capture("Bundle outlook")
        back()
        tap("bundle.review")
        let send = app.buttons.matching(NSPredicate(format: "identifier == 'bundle.post' OR label == 'Post 12 orders'")).firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 8))
        send.tap()
        count(12)
        tap("dispatch.undo")
        count(0)
        tap("dispatch.redo")
        count(12)
        capture("All twelve desks")
        back()
        closeFirst()
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Day 2 of 7"].waitForExistence(timeout: 60))
        app.tabBars.buttons["Logbook"].tap()
        tap("logbook.paper")
        capture("Back issues")
        tap("press.issue.1")
        XCTAssertTrue(app.staticTexts["THE WAKE"].waitForExistence(timeout: 8))
        capture("Published edition")
    }

    func testCharterOrderAndScoredWatch() {
        tap("dispatch.charter")
        tap("charter.goals")
        tap("charter.raise")
        capture("Goal difficulty")
        back()
        tap("charter.calendar")
        tap("calendar.fill")
        tap("calendar.day.2")
        capture("Scheduled allocation")
        tap("calendar.lock")
        tap("calendar.accept")
        capture("Watch calendar")
        back()
        tap("charter.compare")
        XCTAssertTrue(app.descendants(matching: .any)["trial.result"].firstMatch.waitForExistence(timeout: 35))
        capture("Schedule trials")
        app.switches["trial.responses"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["trial.result"].firstMatch.waitForExistence(timeout: 20))
        capture("Incident trials")
        back()
        tap("charter.today")
        capture("Charter estimate")
        back()
        tap("charter.medals")
        capture("Medal targets")
        back()
        tap("charter.save")
        XCTAssertTrue(app.staticTexts["Saved for day 1."].waitForExistence(timeout: 12))
        capture("Signed charter")
        back()
        back()
        closeFirst()
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Day 2 of 7"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["28/28"].exists)
        app.tabBars.buttons["Logbook"].tap()
        tap("logbook.charter")
        let score = app.staticTexts["charter.score"]
        XCTAssertTrue(score.waitForExistence(timeout: 10))
        XCTAssertTrue(score.label.hasPrefix("12 / 112 points"), score.label)
        capture("Scored charter")
        tap("charter.review")
        XCTAssertTrue(app.navigationBars["Performance review"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Day 1 · 12 pt"].waitForExistence(timeout: 8))
        capture("Charter review")
        tap("Day 1 · 12 pt")
        XCTAssertTrue(app.navigationBars["Day 1 · 75%"].waitForExistence(timeout: 8))
        capture("Watch score")
    }

    func testShipPressLeadProductionAndDistribution() {
        tap("dispatch.filter")
        tap("Life on board")
        tap("desk.Ship press")
        tap("press.lineup")
        capture("Story board")
        tap("press.story.Chef’s table")
        tap("press.lead")
        tap("press.add")
        capture("Commission a story")
        app.navigationBars["Commission"].buttons["Cancel"].tap()
        back()
        tap("press.delivery")
        app.steppers["press.copies"].buttons.element(boundBy: 1).tap()
        capture("Distribution")
        back()
        tap("press.read")
        capture("Paper proof")
        back()
        tap("press.compare")
        tap("press.use")
        capture("Edition trials")
        back()
        tap("press.outlook")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Forecast press fees'")).firstMatch.waitForExistence(timeout: 30))
        capture("Circulation outlook")
        back()
        capture("Ship press")
        tap("order.post")
        count(1)
    }

    private func closeFirst() {
        tap("bridge.incident")
        let free = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'incident.response.'")).firstMatch
        XCTAssertTrue(free.waitForExistence(timeout: 10))
        free.tap()
        tap("Return to voyage")
        tap("bridge.close")
        app.alerts.buttons["Close day"].tap()
        XCTAssertTrue(app.staticTexts["Day 2 of 7"].waitForExistence(timeout: 30))
    }

    private func back() {
        let arrow = app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")).firstMatch
        XCTAssertTrue(arrow.waitForExistence(timeout: 8))
        arrow.tap()
    }

    private func count(_ number: Int) {
        let value = "\(number) of 12 desks posted"
        let check = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label == %@", value),
                                              object: app.staticTexts["dispatch.count"])
        XCTAssertEqual(XCTWaiter.wait(for: [check], timeout: 15), .completed)
    }

    private func capture(_ name: String) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.4))
        let file = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        file.name = name
        file.lifetime = .keepAlways
        add(file)
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = app.buttons[id].firstMatch
        if !target.exists { _ = target.waitForExistence(timeout: 3) }
        for step in 0..<9 {
            let frame = target.exists ? target.frame : .zero
            // A disabled, translucent save bar can obscure a hittable history row.
            let visible = id != "charter.review" || (frame.midY > 100 && frame.midY < app.frame.maxY - 180)
            if visible && !frame.isEmpty && target.isHittable { target.tap(); return }
            let down = frame.isEmpty ? step < 6 : frame.midY >= app.frame.midY
            let from = app.coordinate(withNormalizedOffset: .init(dx: 0.08, dy: down ? 0.72 : 0.32))
            let to = app.coordinate(withNormalizedOffset: .init(dx: 0.08, dy: down ? 0.34 : 0.70))
            from.press(forDuration: 0.06, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.07)
        }
        XCTFail("Could not reach \(id) · \(app.debugDescription)", file: file, line: line)
    }
}

