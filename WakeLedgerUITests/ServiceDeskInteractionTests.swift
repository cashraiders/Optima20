import XCTest

final class ServiceDeskInteractionTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchEnvironment["WAKE_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let skip = app.buttons["Skip guide"]
        XCTAssertTrue(skip.waitForExistence(timeout: 80), "The isolated voyage should open the bridge guide.")
        skip.tap()
    }

    func testHotelPostsCabinUpgradeAndBreakfastOrder() {
        openOffice("Guest services")
        tap(app.buttons["hotel.rooms"])
        tap(app.buttons["hotel.upgrade.Inside"])
        capture("Guest services - cabin manifest")
        back()
        tap(app.buttons["hotel.breakfast"])
        tap(app.buttons["Use the watch suggestion"])
        XCTAssertTrue(textStarting("Trays ordered · 3").exists)
        capture("Guest services - breakfast round")
        back()
        post("Guest services")
        relaunchAndOpen("Guest services")
        tap(app.buttons["hotel.breakfast"])
        XCTAssertTrue(textStarting("Trays ordered · 3").waitForExistence(timeout: 12))
    }

    func testEnginePostsGeneratorDispatchAndPassageSpeed() {
        openOffice("Engine room")
        tap(app.buttons["plant.area.Switchboard"])
        tap(app.buttons["plant.balance"])
        capture("Engine room - switchboard")
        back()
        tap(app.buttons["plant.area.Fuel & passage"])
        let speed = increment("Ordered speed")
        tap(app.buttons["Estimate bunker order"])
        capture("Engine room - fuel and passage")
        back()
        post("Engine room")
        relaunchAndOpen("Engine room")
        tap(app.buttons["plant.area.Fuel & passage"])
        XCTAssertTrue(textStarting(speed).waitForExistence(timeout: 12))
    }

    func testGalleyPostsMenuExchangeAndExtraReservePan() {
        openOffice("Galley")
        tap(buttonStarting("Menu & recipes"))
        tap(app.buttons["Exchange main and alternative"])
        let reserve = increment("Reserve pans")
        capture("Galley - menu and reserve")
        back()
        tap(buttonStarting("Menu rehearsal"))
        tap(app.buttons["Compare the day's menus"])
        XCTAssertTrue(textStarting("Guests served").waitForExistence(timeout: 12))
        capture("Galley - menu rehearsal")
        back()
        post("Galley")
        relaunchAndOpen("Galley")
        tap(buttonStarting("Menu & recipes"))
        XCTAssertTrue(textStarting(reserve).waitForExistence(timeout: 12))
    }

    private func openOffice(_ name: String) {
        tap(app.buttons["bridge.operations"])
        tap(app.buttons["desk." + name])
        XCTAssertTrue(app.buttons["order.post"].waitForExistence(timeout: 12))
    }

    private func post(_ name: String) {
        tap(app.buttons["order.post"])
        let receipt = app.staticTexts["dispatch.receipt"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 12))
        XCTAssertEqual(receipt.label, name + " posted for day 1.")
        XCTAssertEqual(app.staticTexts["dispatch.count"].label, "1 of 12 desks posted")
    }

    private func relaunchAndOpen(_ name: String) {
        app.terminate()
        app.launch()
        tap(app.buttons["bridge.operations"])
        XCTAssertEqual(app.staticTexts["dispatch.count"].label, "1 of 12 desks posted")
        tap(app.buttons["desk." + name])
        XCTAssertTrue(app.buttons["order.post"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["order.post"].isEnabled, "An unchanged posted draft cannot be posted again.")
    }

    private func increment(_ prefix: String) -> String {
        let control = app.steppers.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        reveal(control)
        let oldLabel = control.label
        let up = control.buttons.element(boundBy: 1)
        XCTAssertTrue(up.exists)
        up.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", oldLabel), object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
        return control.label
    }

    private func back() {
        let back = app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")).firstMatch
        tap(back)
    }

    private func buttonStarting(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func textStarting(_ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        reveal(element, file: file, line: line)
        element.tap()
    }

    private func reveal(_ element: XCUIElement, underDraft: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        if !element.exists { _ = element.waitForExistence(timeout: 2) }
        for attempt in 0..<12 {
            let frame = element.exists ? element.frame : .zero
            // SwiftUI exposes partly visible rows below the pinned draft quote as hittable.
            let clear = !underDraft || (frame.midY > 86 && frame.midY < app.frame.maxY - 87)
            if clear && !frame.isEmpty && element.isHittable { return }
            let down = frame.isEmpty ? attempt < 8 : frame.midY >= app.frame.midY
            let source = app.coordinate(withNormalizedOffset: .init(dx: 0.075, dy: down ? 0.70 : 0.32))
            let destination = app.coordinate(withNormalizedOffset: .init(dx: 0.075, dy: down ? 0.34 : 0.72))
            source.press(forDuration: 0.07, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 0.08)
        }
        XCTFail("Could not reach \(element). " + app.debugDescription, file: file, line: line)
    }

    private func capture(_ name: String) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.7))
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}

// The compact-device route checks both the saved setting and every related worksheet.
extension ServiceDeskInteractionTests {
    private func inspect(_ title: String, from control: XCUIElement, edit: () -> Void = {}) {
        reveal(control, underDraft: true)
        control.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 20), title)
        edit()
        capture(title.replacingOccurrences(of: "&", with: "and"))
        back()
    }

    private func verifyReposted(_ desk: String, field: String, in section: XCUIElement) {
        post(desk)
        tap(app.buttons["desk." + desk])
        reveal(section, underDraft: true)
        section.tap()
        let saved = app.steppers.matching(NSPredicate(format: "label == %@", field)).firstMatch
        reveal(saved)
        XCTAssertEqual(saved.label, field)
    }

    func testFreshWaterAndPlantOutlook() {
        openOffice("Engine room")
        let water = app.buttons["plant.area.Water works"]
        var setting = ""
        inspect("Water works", from: water) {
            setting = increment("Tank reserve")
            tap(app.buttons["Match production to reserve"])
        }
        for area in ["Climate control", "Maintenance bay", "Environmental desk", "Passage planner", "Meter log"] {
            inspect(area, from: app.buttons["plant.area." + area])
        }
        verifyReposted("Engine room", field: setting, in: water)
    }

    func testHotelLinenAndProgramReviews() {
        openOffice("Guest services")
        let linen = app.buttons["hotel.laundry"]
        var setting = ""
        inspect("Linen room", from: linen) { setting = increment("Wash batches") }
        inspect("Guest requests", from: app.buttons["hotel.requests"])
        inspect("Guest itineraries", from: app.buttons["hotel.itineraries"])
        for venue in ["Meridia Theater", "Pool deck", "Observation salon"] {
            inspect(venue, from: app.buttons["hotel.venue." + venue])
        }
        inspect("Guest reviews", from: app.buttons["hotel.reviews"]) {
            inspect("Compare service plans", from: app.buttons["hotel.compare"])
        }
        verifyReposted("Guest services", field: setting, in: linen)
    }

    func testDiningCapacityAndStores() {
        openOffice("Galley")
        let dining = buttonStarting("Dining room")
        var setting = ""
        inspect("Dining room", from: dining) { setting = increment("Dining tables") }
        for title in ["Production line", "Pantry manifest", "Provision orders"] {
            inspect(title, from: buttonStarting(title))
        }
        inspect("Supply outlook", from: buttonStarting("Supply outlook")) {
            XCTAssertTrue(increment("Forecast horizon").contains("4 days"))
        }
        inspect("Quality & waste", from: buttonStarting("Quality & waste"))
        verifyReposted("Galley", field: setting, in: dining)
    }

    func testApproachWindowAndPortCalendar() {
        openOffice("Shore desk")
        let berth = app.buttons["shore.approach"]
        var setting = ""
        inspect("Arrival & berth", from: berth) { setting = increment("Return buffer") }
        inspect("Port calendar", from: buttonStarting("Port calendar"))
        inspect("Old town", from: buttonStarting("Old town"))
        verifyReposted("Shore desk", field: setting, in: berth)
    }

    func testClassCapacityAndWages() {
        openOffice("Crew rotation")
        let school = app.buttons["roster.training"]
        var setting = ""
        inspect("Training room", from: school) {
            setting = increment("Class seats")
            tap(buttonStarting("Offer "))
            XCTAssertTrue(textStarting("3 priority class requests filed.").waitForExistence(timeout: 10))
        }
        inspect("Workload & expenses", from: app.buttons["Workload & expenses"])
        verifyReposted("Crew rotation", field: setting, in: school)
    }
}

extension ServiceDeskInteractionTests {
    func testClosedWatchReceiptsAcrossHotelEngineeringAndGalley() {
        tap(app.buttons["bridge.operations"])
        for desk in ["Engine room", "Galley", "Guest services"] {
            tap(app.buttons["desk." + desk])
            tap(app.buttons["order.post"])
            let notice = app.staticTexts["dispatch.receipt"]
            let receipt = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", desk + " posted for day 1."), object: notice)
            XCTAssertEqual(XCTWaiter.wait(for: [receipt], timeout: 12), .completed)
        }
        back()
        tap(app.buttons["bridge.incident"])
        tap(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'incident.response.'")).firstMatch)
        tap(app.buttons["Return to voyage"])
        tap(app.buttons["bridge.close"])
        app.alerts.buttons["Close day"].tap()
        XCTAssertTrue(app.staticTexts["Day 2 of 7"].waitForExistence(timeout: 12))
        tap(app.buttons["bridge.operations"])
        XCTAssertEqual(app.staticTexts["dispatch.count"].label, "3 of 12 desks posted")
        for (office, name, section, finding) in [
            ("Engine room", "Meter log", "plant.area.Meter log", "Watches recorded"),
            ("Guest services", "Guest reviews", "hotel.reviews", "Watches recorded · 1"),
            ("Galley", "Quality & waste", "", "Day 1 · ")
        ] {
            tap(app.buttons["desk." + office])
            XCTAssertTrue(app.buttons["order.post"].waitForExistence(timeout: 12))
            let control = section.isEmpty ? buttonStarting(name) : app.buttons[section]
            // These history links end the office list. Flick to the bottom before
            // locating the row to avoid beginning a long press on another action.
            app.swipeUp(velocity: .fast)
            reveal(control, underDraft: true)
            control.tap()
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 12))
            let record = textStarting(finding)
            if office != "Engine room" { app.swipeUp(velocity: .fast) }
            reveal(record)
            XCTAssertTrue(record.label.hasPrefix(finding))
            capture(office + " history")
            back()
            XCTAssertFalse(app.buttons["order.post"].isEnabled)
            tap(app.buttons["order.cancel"])
        }
    }
}
