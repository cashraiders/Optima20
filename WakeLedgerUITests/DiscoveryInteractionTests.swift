import XCTest

final class DiscoveryInteractionTests: XCTestCase {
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
        XCTAssertTrue(app.staticTexts["dispatch.count"].waitForExistence(timeout: 12))
    }

    func testReclaimMaterialAndPlanPickups() {
        tap("desk.Sustainability")
        page("eco.refill") { self.tap("eco.match") }
        for item in ["sort", "workshop", "freight", "carbon", "audit", "lab", "route", "log"] {
            page("eco." + item)
        }
        post("Sustainability")
    }

    func testExploreFieldMethodsAndDiscoveryGallery() {
        tap("desk.Discovery lab")
        page("survey.field") {
            let duration = self.app.steppers.firstMatch
            XCTAssertTrue(duration.waitForExistence(timeout: 8))
            duration.buttons.element(boundBy: 1).tap()
            XCTAssertTrue(self.app.staticTexts["60 min"].exists || duration.label.contains("60"))
        }
        for item in ["gear", "bench", "atlas", "gallery", "goal", "compare", "log", "habitats"] {
            page("survey." + item)
        }
        post("Discovery lab")
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = app.buttons[id].firstMatch
        for attempt in 0..<10 {
            let frame = target.exists ? target.frame : .zero
            if !frame.isEmpty && frame.midY < app.frame.maxY - 92 && target.isHittable {
                target.tap()
                return
            }
            let down = frame.isEmpty ? attempt < 7 : frame.midY >= app.frame.midY
            let start = app.coordinate(withNormalizedOffset: .init(dx: 0.06, dy: down ? 0.76 : 0.32))
            let end = app.coordinate(withNormalizedOffset: .init(dx: 0.06, dy: down ? 0.36 : 0.72))
            start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.07)
        }
        XCTFail("Could not reach \(id) · \(app.debugDescription)", file: file, line: line)
    }

    private func page(_ id: String, action: (() -> Void)? = nil) {
        tap(id)
        let back = app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        action?()
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = id.replacingOccurrences(of: ".", with: "-")
        image.lifetime = .keepAlways
        add(image)
        back.tap()
    }

    private func post(_ name: String) {
        tap("order.post")
        let reading = app.staticTexts["dispatch.count"]
        let value = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label == '1 of 12 desks posted'"), object: reading)
        XCTAssertEqual(XCTWaiter.wait(for: [value], timeout: 12), .completed, name)
    }
}
