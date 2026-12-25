import XCTest

/// Hands-on use of the five offices shares the same charge, previous orders and watch ledger.
final class DispatchWalkthroughTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchEnvironment["WAKE_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let skip = app.buttons["Skip guide"]
        XCTAssertTrue(skip.waitForExistence(timeout: 80))
        skip.tap()
        tap("bridge.operations")
        checkCount(0)
    }

    func testTourScheduleAndWorkforceDraft() {
        capture("Ship-operations")
        tap("desk.Shore desk")
        tap("shore.movements")
        XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout: 8))
        app.sliders.firstMatch.adjust(toNormalizedSliderPosition: 0.9)
        capture("Passenger-movements")
        back()
        tap("shore.compare")
        capture("Berth-comparison")
        back()
        tap("shore.tours")
        tap("shore.optimize")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Compared 24 gate orders'")).firstMatch.waitForExistence(timeout: 8))
        capture("Tour-bookings")
        back()
        capture("Shore-desk")
        tap("order.post")
        checkCount(1)
        tap("desk.Crew rotation")
        tap("roster.bill")
        capture("Watch-bill")
        back()
        tap("roster.people")
        tap("crew.person.0")
        capture("Crew-order")
        back()
        back()
        tap("roster.compare")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Mean quality'")).firstMatch.waitForExistence(timeout: 30))
        capture("Rotation-comparison")
        back()
        tap("order.post")
        checkCount(2)
        tap("dispatch.undo")
        checkCount(1)
        tap("dispatch.redo")
        checkCount(2)
        app.terminate()
        app.launch()
        tap("bridge.operations", timeout: 55)
        checkCount(2)
        tap("desk.Shore desk")
        XCTAssertTrue(app.buttons["order.post"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["order.post"].isEnabled)
        tap("order.cancel")
        checkCount(2)
    }

    func testAllOfficesFinanceRehearsalCloseAndReopen() {
        for (index, office) in ["Shore desk", "Crew rotation", "Engine room", "Guest services", "Galley"].enumerated() {
            tap("desk." + office)
            tap("order.post")
            checkCount(index + 1)
        }
        capture("Orders-posted")
        tap("dispatch.outlook")
        let arrival = app.staticTexts["dispatch.balance"]
        XCTAssertTrue(arrival.waitForExistence(timeout: 30))
        let baseline = arrival.label
        capture("Watch-rehearsal")
        app.steppers.firstMatch.buttons.element(boundBy: 1).tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label != %@", baseline), object: arrival)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 25), .completed)
        back()
        back()
        tap("bridge.incident")
        let response = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'incident.response.'")).firstMatch
        XCTAssertTrue(response.waitForExistence(timeout: 8))
        response.tap()
        tap("Return to voyage")
        tap("bridge.close")
        app.alerts.buttons["Close day"].tap()
        XCTAssertTrue(app.staticTexts["Day 2 of 7"].waitForExistence(timeout: 12))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Day 2 of 7"].waitForExistence(timeout: 55))
        tap("bridge.operations")
        checkCount(5)
        back()
        app.tabBars.buttons["Logbook"].tap()
        tap("logbook.operations")
        XCTAssertTrue(app.buttons["Share full report"].waitForExistence(timeout: 10))
        capture("Operations-ledger")
    }

    private func checkCount(_ count: Int) {
        let reading = app.staticTexts["dispatch.count"]
        let value = "\(count) of 12 desks posted"
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label == %@", value), object: reading)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 12), .completed)
    }

    private func tap(_ id: String, timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line) {
        let target = app.buttons[id].firstMatch
        if !target.exists { _ = target.waitForExistence(timeout: timeout) }
        for attempt in 0..<8 {
            let frame = target.exists ? target.frame : .zero
            let worksheet = id.hasPrefix("shore.") || id.hasPrefix("roster.")
            if !frame.isEmpty && (!worksheet || frame.midY < app.frame.maxY - 92) && target.isHittable {
                target.tap()
                return
            }
            let down = frame.isEmpty ? attempt < 5 : frame.midY >= app.frame.midY
            let start = app.coordinate(withNormalizedOffset: .init(dx: 0.06, dy: down ? 0.76 : 0.32))
            start.press(forDuration: 0.06, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.06, dy: down ? 0.36 : 0.72)), withVelocity: .slow, thenHoldForDuration: 0.07)
        }
        XCTFail("Could not reach \(id) · \(app.debugDescription)", file: file, line: line)
    }

    private func back() {
        let back = app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        back.tap()
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
