import XCTest

/// Archive tests never overwrite a user-selected file. Only the isolated app folder is modified.
final class ArchiveInteractionTests: XCTestCase {
    private let app = XCUIApplication()
    private var tabs: XCUIElement { app.tabBars.firstMatch }

    func testExportResetImportAndRestorePreferences() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("This test exercises both reset options on an isolated simulator.")
        #else
        continueAfterFailure = false
        app.launchEnvironment["WAKE_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        tap("Skip guide", timeout: 45)
        tap("ship.pools")
        tap("ship.crew.plus")
        tap("ship.commit")
        XCTAssertTrue(app.staticTexts["26/28"].waitForExistence(timeout: 6))
        tabs.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["settings.motion"].waitForExistence(timeout: 10))
        capture("Settings")
        setPreference("settings.motion", to: "Off")
        setPreference("settings.sound", to: "On")
        tap("Data management")
        tap("backup.export")
        assertReceipt("Exported 1 voyage to the local backup.")
        capture("Backup")
        tap("archive.reset")
        app.alerts.buttons["Cancel"].tap()
        let dismiss = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.alerts.firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [dismiss], timeout: 8), .completed)
        tap("archive.reset")
        app.alerts.buttons["Erase voyages"].tap()
        assertReceipt("Archive reset. Aurora Passage is ready.")
        tabs.buttons["Bridge"].tap()
        XCTAssertTrue(app.staticTexts["25/28"].waitForExistence(timeout: 5))
        tabs.buttons["Settings"].tap()
        tap("backup.import")
        XCTAssertTrue(app.alerts.buttons["Import archive"].waitForExistence(timeout: 8), app.debugDescription)
        app.alerts.buttons["Import archive"].tap()
        assertReceipt("Imported 1 voyage.")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["26/28"].waitForExistence(timeout: 40))
        tabs.buttons["Settings"].tap()
        XCTAssertEqual(app.buttons["settings.motion"].value as? String, "Off")
        XCTAssertEqual(app.buttons["settings.sound"].value as? String, "On")
        tap("Data management")
        tap("archive.eraseAll")
        app.alerts.buttons["Erase local data"].tap()
        tap("Skip guide", timeout: 15)
        XCTAssertTrue(app.staticTexts["25/28"].waitForExistence(timeout: 10))
        tabs.buttons["Settings"].tap()
        XCTAssertEqual(app.buttons["settings.motion"].value as? String, "On")
        XCTAssertEqual(app.buttons["settings.sound"].value as? String, "Off")
        tap("Data management")
        XCTAssertTrue(app.buttons["backup.export"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["backup.import"].exists)
        #endif
    }

    private func setPreference(_ identifier: String, to expected: String) {
        let row = app.buttons[identifier]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertNotEqual(row.value as? String, expected)
        XCTAssertTrue(row.isHittable)
        row.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed, row.debugDescription)
    }

    private func assertReceipt(_ message: String) {
        let receipt = app.staticTexts["archive.feedback"]
        if !receipt.exists || !receipt.isHittable { app.swipeDown() }
        let condition = NSPredicate(format: "label == %@", message)
        let verified = XCTNSPredicateExpectation(predicate: condition, object: receipt)
        XCTAssertEqual(XCTWaiter.wait(for: [verified], timeout: 10), .completed, app.debugDescription)
    }

    func testNativeFilesDialogsAndCancellation() {
        app.launchEnvironment["WAKE_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        continueAfterFailure = false
        app.launch()
        tap("Skip guide", timeout: 60)
        tabs.buttons["Settings"].tap()
        tap("Data management")
        tap("archive.export")
        tap("Cancel", timeout: 55)
        tap("archive.import")
        tap("Cancel", timeout: 55)
        XCTAssertTrue(app.buttons["archive.export"].waitForExistence(timeout: 5))
        tabs.buttons["Bridge"].tap()
        XCTAssertTrue(app.staticTexts["25/28"].waitForExistence(timeout: 6))
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func tap(_ id: String, timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        if !button.exists { _ = button.waitForExistence(timeout: timeout) }
        for attempt in 0..<4 {
            if button.exists && button.isHittable { button.tap(); return }
            if id == "Cancel" { break }
            let frame = button.exists ? button.frame : .zero
            let down = frame.isEmpty ? (attempt < 2) : frame.midY > app.frame.midY
            let from = app.coordinate(withNormalizedOffset: .init(dx: 0.07, dy: down ? 0.76 : 0.30))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.07, dy: down ? 0.31 : 0.75)),
                       withVelocity: .slow, thenHoldForDuration: 0.10)
        }
        XCTFail("Could not operate \(id) in \(app.debugDescription)", file: file, line: line)
    }
}
