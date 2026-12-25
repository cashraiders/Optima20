import XCTest

final class WakeLedgerFlowTests: XCTestCase {
    private let app = XCUIApplication()
    private var passageName = "Sundown Passage"
    private var tabs: XCUIElement { app.tabBars.firstMatch }

    override func setUpWithError() throws {
        continueAfterFailure = false
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["WAKE_TEST_RUN"] = UUID().uuidString
        app.launch()
    }

    func testVoyageFromDepartureToArrival() throws {
        let next = app.buttons["briefing.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 40))
        attachScreen("Guide")
        completeBriefing()
        XCTAssertTrue(tabs.waitForExistence(timeout: 12))
        attachScreen("Aurora")
        try inspectSettings()
        createPassage()
        attachScreen("01-Bridge")
        assignResources()
        for day in 1...3 { closeWatch(day: day) }
        inspectRecord()
        selectOpeningPassage()
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Aurora Passage"].waitForExistence(timeout: 12))
        tap(app.buttons["Voyages"])
        XCTAssertTrue(app.buttons.containingLabel(passageName).firstMatch.waitForExistence(timeout: 12))
    }

    private func completeBriefing() {
        for _ in 0..<3 { tap(app.buttons["briefing.next"]) }
    }

    private func inspectSettings() throws {
        tap(tabs.buttons["Settings"])
        attachScreen("Settings")
        tap(app.buttons.containingLabel("Guide to the bridge").firstMatch)
        completeBriefing()
        XCTAssertTrue(app.descendants(matching: .any)["settings.privacy"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.descendants(matching: .any)["settings.contact"].exists)
        XCTAssertTrue(app.buttons["settings.rate"].exists)
        attachScreen("Privacy")
        tap(app.buttons.containingLabel("Data management").firstMatch)
        XCTAssertTrue(app.buttons["archive.export"].waitForExistence(timeout: 12))
        attachScreen("Archive")
        back()
        tap(app.buttons.containingLabel("About Wake Ledger").firstMatch)
        XCTAssertTrue(app.staticTexts["How the readings work"].waitForExistence(timeout: 12))
        attachScreen("About")
        back()
        tap(app.buttons.containingLabel("Port directory").firstMatch)
        XCTAssertTrue(app.buttons["harbor.source"].waitForExistence(timeout: 12))
        attachScreen("Ports")
        tap(app.buttons.containingLabel("Directory source").firstMatch)
        XCTAssertTrue(app.textFields["HTTPS site address"].waitForExistence(timeout: 12))
        attachScreen("Source")
        XCTAssertFalse(app.buttons["Download directory"].isEnabled)
        tap(app.buttons["Close"])
        let dismissal = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["Close"])
        XCTAssertEqual(XCTWaiter.wait(for: [dismissal], timeout: 15), .completed)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.65))
        tap(app.buttons.containingLabel("Barcelona").firstMatch)
        XCTAssertTrue(app.staticTexts["Turnaround"].waitForExistence(timeout: 12))
        attachScreen("Barcelona")
        tap(app.buttons["port.close"])
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["port.close"])
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 15), .completed)
        tap(app.buttons.containingLabel("Coverage check").firstMatch, upward: false)
        XCTAssertTrue(app.staticTexts["Onboard estimate"].waitForExistence(timeout: 12))
        attachScreen("Coverage")
        tap(app.buttons["coverage.close"])
        let cleared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["coverage.close"])
        XCTAssertEqual(XCTWaiter.wait(for: [cleared], timeout: 15), .completed)
        back()
        tap(tabs.buttons["Bridge"])
    }

    private func createPassage() {
        tap(app.buttons["Voyages"])
        XCTAssertTrue(app.buttons["Plan a voyage"].waitForExistence(timeout: 12))
        attachScreen("Register")
        let existing = app.buttons.allElementsBoundByIndex.map(\.label)
        let names = ["Sundown Passage", "Amber Passage", "Meridian Passage", "Pelagos Passage", "Cobalt Passage", "Mariner Passage"]
        if let available = names.first(where: { name in !existing.contains(where: { $0.contains(name) }) }) {
            passageName = available
        } else {
            var suffix = 2
            while existing.contains(where: { $0.contains("Sundown Passage \(suffix)") }) {
                suffix += 1
            }
            passageName = "Sundown Passage \(suffix)"
        }
        tap(app.buttons["Plan a voyage"])
        let field = app.textFields["Voyage name"]
        tap(field)
        field.typeText(passageName + "\n")
        tap(app.buttons.containingLabel("Aegean Crossing").firstMatch)
        let stepper = app.steppers.firstMatch
        for _ in 0..<4 {
            tap(stepper.buttons.element(boundBy: 0))
        }
        attachScreen("NewVoyage")
        tap(app.buttons["voyage.open"])
        XCTAssertTrue(app.staticTexts[passageName].waitForExistence(timeout: 12), app.debugDescription)
    }

    private func assignResources() {
        tap(tabs.buttons["Departments"])
        tap(app.buttons["manifest.cabins"])
        tap(app.buttons["Increase crew"])
        tap(app.buttons["Increase allowance by $50"])
        attachScreen("Allocation")
        tap(app.buttons["allocation.save"])
        let row = app.buttons["manifest.cabins"]
        XCTAssertTrue(row.waitForExistence(timeout: 12))
        XCTAssertTrue(row.label.contains("7 crew"), row.label)
        XCTAssertTrue(row.label.contains("$800"), row.label)
        attachScreen("02-Departments")
        tap(tabs.buttons["Bridge"])
    }

    private func closeWatch(day: Int) {
        tap(app.buttons["bridge.incident"])
        let choice = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'incident.response.'")).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 12))
        if day == 1 { attachScreen("03-Incident") }
        tap(choice)
        if day == 1 { attachScreen("Decision") }
        tap(app.buttons["Return to voyage"])
        tap(app.buttons["bridge.close"])
        tap(app.alerts.buttons["Close day"])
    }

    private func inspectRecord() {
        XCTAssertTrue(app.buttons["Read passage log"].waitForExistence(timeout: 10))
        attachScreen("Arrival")
        tap(app.buttons["Read passage log"])
        tap(app.buttons["Incidents"])
        XCTAssertTrue(app.descendants(matching: .any)["log.incident.3"].waitForExistence(timeout: 12))
        tap(app.buttons["Watches"])
        XCTAssertTrue(app.descendants(matching: .any)["log.watch.3"].waitForExistence(timeout: 12))
        tap(app.buttons["All"])
        XCTAssertTrue(app.descendants(matching: .any)["log.completion.3"].waitForExistence(timeout: 12))
        attachScreen("04-Logbook")
    }

    private func selectOpeningPassage() {
        tap(tabs.buttons["Bridge"])
        tap(app.buttons["Voyages"], upward: false)
        tap(app.buttons.containingLabel("Aurora Passage").firstMatch)
        XCTAssertTrue(app.staticTexts["Aurora Passage"].waitForExistence(timeout: 12))
    }

    private func back() {
        tap(app.navigationBars.buttons.firstMatch)
    }

    private func attachScreen(_ name: String) {
        _ = app.wait(for: .runningForeground, timeout: 2)
        // The accessibility tree can publish the destination while its sheet is still sliding.
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.75))
        let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        capture.name = name
        capture.lifetime = .keepAlways
        add(capture)
    }

    private func tap(_ element: XCUIElement, upward: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        if !element.exists { _ = element.waitForExistence(timeout: 1.6) }
        for _ in 0..<5 {
            if element.exists && element.isHittable {
                element.tap()
                return
            }
            let rect = element.exists ? element.frame : .zero
            let towardBottom = rect.isEmpty ? upward : rect.midY > app.frame.midY
            let surface = app.coordinate(withNormalizedOffset: .init(dx: 0.075, dy: towardBottom ? 0.72 : 0.34))
            surface.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.075, dy: towardBottom ? 0.40 : 0.67)),
                          withVelocity: .slow, thenHoldForDuration: 0.12)
        }
        XCTAssertTrue(element.waitForExistence(timeout: 12) && element.isHittable, "Could not reach \(element) in \(app.debugDescription)", file: file, line: line)
        element.tap()
    }
}

private extension XCUIElementQuery {
    func containingLabel(_ fragment: String) -> XCUIElementQuery {
        matching(NSPredicate(format: "label CONTAINS[c] %@", fragment))
    }
}
