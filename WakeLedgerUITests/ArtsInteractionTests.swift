import XCTest

final class ArtsInteractionTests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchEnvironment["WAKE_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["Skip guide"].waitForExistence(timeout: 80))
        app.buttons["Skip guide"].tap()
        tap("bridge.operations")
        tap("dispatch.filter")
        tap("Life on board")
    }

    func testCompanyRehearsalReservationsAndTour() {
        tap("desk.Show production")
        XCTAssertTrue(app.buttons["order.post"].waitForExistence(timeout: 12))
        capture("Show production")
        visit("stage.call", "Stage call sheet")
        visit("Casting & rest", "Company casting")
        visit("Technical desk", "Stage lighting")
        visit("stage.seating", "Box office") {
            visit("Season passes", "Season passes")
            tap("Share holds by demand")
            XCTAssertTrue(app.buttons["Release all holds"].exists)
        }
        visit("Promote the show", "Show promotion")
        visit("Audience forecast", "Audience forecast")
        visit("stage.compare", "Playbill comparison")
        visit("Tour calendar", "Tour calendar") {
            tap("Replace dates with rotating bill")
            XCTAssertTrue(app.buttons["Release future dates"].isEnabled)
        }
        post("Show production")
    }

    func testClubCalendarLineupsTrainingAndSupplies() {
        tap("desk.Sports club")
        XCTAssertTrue(app.buttons["order.post"].waitForExistence(timeout: 12))
        capture("Sports club")
        visit("club.schedule", "Court conditions") {
            visit("Season calendar", "Sports dates") {
                tap("Rotate sports after today")
                XCTAssertTrue(app.buttons["Clear future bookings"].isEnabled)
            }
        }
        visit("club.league", "League table") { visit("club.team.Kites", "Kites lineup") }
        visit("club.coaches", "Coaches") {
            tap("Match coaches to classes")
            visit("club.class.0", "Morning clinic")
        }
        visit("Equipment locker", "Sports supplies") { tap("Fit orders to scheduled use") }
        visit("Compare tournaments", "Tournament comparison")
        post("Sports club")
    }

    private func post(_ title: String) {
        tap("order.post")
        let receipt = app.staticTexts["dispatch.receipt"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 15))
        XCTAssertEqual(receipt.label, title + " posted for day 1.")
        XCTAssertEqual(app.staticTexts["dispatch.count"].label, "1 of 12 desks posted")
    }

    private func visit(_ id: String, _ photo: String, edit: () -> Void = {}) {
        tap(id)
        let back = app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        edit()
        capture(photo)
        back.tap()
    }

    private func capture(_ name: String) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.45))
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let control = app.buttons[id].firstMatch
        if !control.exists { _ = control.waitForExistence(timeout: 2) }
        // The charge footer belongs to the order root. A pushed list can use the full safe area.
        let margin: CGFloat = app.buttons["order.post"].exists ? 100 : 44
        for attempt in 0..<9 {
            let frame = control.exists ? control.frame : .zero
            let clear = id == "order.post" || id == "Life on board" || (frame.midY > 94 && frame.midY < app.frame.maxY - margin)
            if clear, !frame.isEmpty, control.isHittable { control.tap(); return }
            let down = frame.isEmpty ? attempt < 6 : frame.midY >= app.frame.midY
            let start = app.coordinate(withNormalizedOffset: .init(dx: 0.065, dy: down ? 0.71 : 0.33))
            let end = app.coordinate(withNormalizedOffset: .init(dx: 0.065, dy: down ? 0.34 : 0.70))
            start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.07)
        }
        XCTFail("Could not reach \(id) · \(app.debugDescription)", file: file, line: line)
    }
}
