import XCTest

/// Opt-in real-service test. Supply TEST_RUNNER_WAKE_HARBOR_ORIGIN when running xcodebuild.
final class HarborConnectionUITests: XCTestCase {
    func testCompareLiveCoverageThenRestoreTheOnboardDirectory() throws {
        let config = ProcessInfo.processInfo.environment
        guard let origin = config["WAKE_HARBOR_ORIGIN"] ?? config["TEST_RUNNER_WAKE_HARBOR_ORIGIN"],
              !origin.isEmpty else { throw XCTSkip("Set TEST_RUNNER_WAKE_HARBOR_ORIGIN to your local Netlify Dev origin.") }
        continueAfterFailure = false
        let app = XCUIApplication()
        let run = UUID().uuidString
        app.launchEnvironment["WAKE_TEST_RUN"] = run
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["Skip guide"].waitForExistence(timeout: 45))
        try tap(app.buttons["Skip guide"], in: app)
        try tap(app.tabBars.buttons["Settings"], in: app)
        try tap(app.buttons["Port directory"], in: app)
        try tap(app.buttons["harbor.source"], in: app)
        let field = app.textFields["HTTPS site address"]
        try tap(field, in: app)
        field.typeText(origin + "\n")
        try tap(app.buttons["Download directory"], in: app)
        let synced = app.staticTexts["harbor.syncMessage"]
        XCTAssertTrue(synced.waitForExistence(timeout: 35), app.debugDescription)
        XCTAssertTrue(synced.label.contains("available offline") || synced.label.contains("up to date"), synced.label)
        try tap(app.buttons["harbor.source"], in: app)
        try tap(app.buttons["Check service status"], in: app)
        XCTAssertTrue(app.staticTexts["The calculation service is ready."].waitForExistence(timeout: 35))
        try tap(app.buttons["Close"], in: app)
        try tap(app.buttons["harbor.calculator"], in: app)
        try tap(app.buttons["Compare with service"], in: app)
        let answer = app.staticTexts["harbor.comparison"]
        XCTAssertTrue(answer.waitForExistence(timeout: 35))
        XCTAssertTrue(answer.label.hasPrefix("The service confirms"), answer.label)
        // On compact screens the receipt is created just below the comparison button.
        let visibleBottom = app.frame.maxY - 20
        for _ in 0..<4 {
            if answer.isHittable && answer.frame.maxY < visibleBottom { break }
            let start = app.coordinate(withNormalizedOffset: .init(dx: 0.24, dy: 0.74))
            let end = app.coordinate(withNormalizedOffset: .init(dx: 0.24, dy: 0.42))
            start.press(forDuration: 0.12, thenDragTo: end)
        }
        XCTAssertTrue(answer.isHittable && answer.frame.maxY < visibleBottom, answer.debugDescription)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Server-confirmed coverage"; shot.lifetime = .keepAlways; add(shot)
        try tap(app.buttons["coverage.close"], in: app)
        try tap(app.buttons["harbor.source"], in: app)
        try tap(app.buttons["Restore onboard edition"], in: app)
        try tap(app.buttons["harbor.source"], in: app)
        XCTAssertFalse(app.buttons["Restore onboard edition"].exists)
        XCTAssertFalse(app.buttons["Check service status"].exists)
        XCTAssertFalse(app.buttons["Download directory"].isEnabled)
        try tap(app.buttons["Close"], in: app)
        try tap(app.buttons["harbor.calculator"], in: app)
        XCTAssertFalse(app.buttons["Compare with service"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["harbor.localEstimate"].firstMatch.exists)
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication) throws {
        _ = element.waitForExistence(timeout: 3)
        for _ in 0..<6 {
            if element.isHittable { element.tap(); return }
            app.swipeUp()
        }
        XCTFail("Could not tap " + element.debugDescription)
    }
}
