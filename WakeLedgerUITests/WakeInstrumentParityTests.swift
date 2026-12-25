import XCTest

/// The same observable assertions run against the original UIKit instruments and the migrated screens.
final class WakeInstrumentParityTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchEnvironment["WAKE_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    func testProjectContingencyAndInspectWatch() {
        openPassage()
        tap(app.tabBars.buttons["Departments"])
        tap(app.buttons["departments.projection"])
        let reading = app.staticTexts["instrument.reading"]
        XCTAssertTrue(reading.waitForExistence(timeout: 4))
        XCTAssertEqual(reading.label, "Day 7 · $7,000")
        tap(app.buttons["projection.more"])
        XCTAssertEqual(reading.label, "Day 7 · $6,300")
        tap(app.buttons["instrument.previous"])
        XCTAssertEqual(reading.label, "Day 6 · $9,400")
        scrollEdge(upward: false)
        capture("Reserve-projection")
        let chart = app.descendants(matching: .any)["instrument.trace"].firstMatch
        chart.coordinate(withNormalizedOffset: .init(dx: 0.045, dy: 0.43)).tap()
        XCTAssertEqual(reading.label, "Now · $28,000")
        tap(app.tabBars.buttons["Bridge"])
        tap(app.buttons["bridge.incident"])
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'incident.response.'")).firstMatch
        tap(first)
        tap(app.buttons["Return to voyage"])
        tap(app.buttons["bridge.close"])
        tap(app.alerts.buttons["Close day"])
        tap(app.tabBars.buttons["Logbook"])
        tap(app.buttons["logbook.analysis"])
        XCTAssertTrue(reading.waitForExistence(timeout: 4))
        XCTAssertEqual(reading.label, "Day 2 · $25,000")
        tap(app.buttons["analysis.mood"])
        XCTAssertTrue(reading.label.contains("% mood"), reading.label)
        tap(app.buttons["instrument.previous"])
        XCTAssertTrue(reading.label.hasPrefix("Day 1 · "), reading.label)
        scrollEdge(upward: false)
        capture("Watch-analysis")
    }

    func testPostSaveAndUndoServiceStrategy() {
        openPassage()
        tap(app.tabBars.buttons["Departments"])
        tap(app.buttons["departments.projection"])
        tap(app.buttons["projection.save"])
        tap(app.buttons["projection.strategy"], upward: false)
        tap(app.buttons["Conserve reserve"])
        capture("Service-strategy")
        tap(app.buttons["projection.apply"])
        XCTAssertTrue(app.buttons["projection.undo"].isEnabled)
        tap(app.buttons["projection.undo"])
        XCTAssertTrue(app.buttons["projection.redo"].isEnabled)
        tap(app.buttons["projection.redo"])
        tap(app.buttons["projection.strategy"], upward: false)
        tap(app.buttons["Saved assignments"])
        tap(app.buttons["projection.apply"])
        let reading = app.staticTexts["instrument.reading"]
        XCTAssertEqual(reading.label, "Day 7 · $7,000")
    }

    private func openPassage() {
        XCTAssertTrue(app.buttons["Skip guide"].waitForExistence(timeout: 45))
        tap(app.buttons["Skip guide"])
        tap(app.tabBars.buttons["Bridge"])
        tap(app.buttons["Voyages"])
        tap(app.buttons["Plan a voyage"])
        let field = app.textFields["Voyage name"]
        tap(field)
        field.typeText("Survey Passage\n")
        tap(app.buttons["voyage.open"])
        XCTAssertTrue(app.staticTexts["Survey Passage"].waitForExistence(timeout: 6))
    }

    private func tap(_ element: XCUIElement, upward: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<6 {
            if element.exists && element.isHittable { element.tap(); return }
            scrollEdge(upward: upward)
        }
        XCTFail("Could not reach \(element) in \(app.debugDescription)", file: file, line: line)
    }

    private func scrollEdge(upward: Bool) {
        let start = app.coordinate(withNormalizedOffset: .init(dx: 0.05, dy: upward ? 0.76 : 0.27))
        let end = app.coordinate(withNormalizedOffset: .init(dx: 0.05, dy: upward ? 0.27 : 0.76))
        start.press(forDuration: 0.06, thenDragTo: end)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
