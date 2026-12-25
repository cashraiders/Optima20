import XCTest

final class TradeInteractionTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchEnvironment["WAKE_TEST_RUN"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["Skip guide"].waitForExistence(timeout: 80))
        app.buttons["Skip guide"].tap()
        tap("bridge.operations")
        tap("dispatch.filter")
        tap("Commerce")
    }

    func testRetailOrderSuppliersPricesAndOutlook() {
        open("Boutiques")
        visit("shelves", image: "Boutique shelves") {
            tap("market.even")
            tap("Suggest window layout")
            tap("Apply suggested layout")
            visit("sku.Postcards", image: "Postcard pricing", destination: "Postcards")
            XCTAssertTrue(app.navigationBars["Shelf plan"].waitForExistence(timeout: 8))
        }
        visit("supplier", image: "Boutique suppliers") { tap("Use forecast targets") }
        visit("floor", image: "Boutique rewards")
        visit("campaign", image: "Campaign studio")
        visit("sales", image: "Boutique receipts")
        visit("risk", image: "Boutique risk")
        visit("outlook", image: "Trading outlook")
        post("Boutiques")
    }

    func testContractOptimizerCargoCareAndLiftWindows() {
        open("Freight desk")
        visit("bids", image: "Freight contracts") {
            tap("freight.select")
            let solution = app.staticTexts["freight.solution"]
            XCTAssertTrue(solution.waitForExistence(timeout: 12))
            XCTAssertTrue(solution.label.contains("pallets"), solution.label)
        }
        visit("hold", image: "Freight stowage") { tap("After lifts") }
        visit("schedule", image: "Freight crane plan")
        visit("lanes", image: "Freight lanes")
        visit("transfers", image: "Transfer outlook") { tap("Rank by on-time delivery") }
        visit("manifest", image: "Freight manifest")
        post("Freight desk")
    }

    private func open(_ office: String) {
        tap("desk." + office)
        XCTAssertTrue(app.buttons["order.post"].waitForExistence(timeout: 12))
        capture(office)
    }

    private func post(_ office: String) {
        tap("order.post")
        let receipt = app.staticTexts["dispatch.receipt"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 12))
        XCTAssertEqual(receipt.label, office + " posted for day 1.")
        XCTAssertEqual(app.staticTexts["dispatch.count"].label, "1 of 12 desks posted")
    }

    private func visit(_ id: String, image: String, destination: String? = nil, edit: () -> Void = {}) {
        tap("trade." + id)
        let bar = destination.map { app.navigationBars[$0] }
        if let bar { XCTAssertTrue(bar.waitForExistence(timeout: 8)) }
        let buttons = bar?.buttons ?? app.navigationBars.buttons
        let back = buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        edit()
        capture(image)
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
        let target = app.buttons[id].firstMatch
        if !target.exists { _ = target.waitForExistence(timeout: 2) }
        for step in 0..<10 {
            let frame = target.exists ? target.frame : .zero
            let pinned = id.hasPrefix("trade.") && !id.hasPrefix("trade.sku.")
            let clear = id == "order.post" || id == "Commerce" || (frame.midY > 88 && frame.midY < app.frame.maxY - (pinned ? 100 : 28))
            if clear && !frame.isEmpty && target.isHittable { target.tap(); return }
            let down = frame.isEmpty ? step < 6 : frame.midY >= app.frame.midY
            let from = app.coordinate(withNormalizedOffset: .init(dx: 0.08, dy: down ? 0.70 : 0.32))
            let to = app.coordinate(withNormalizedOffset: .init(dx: 0.08, dy: down ? 0.34 : 0.72))
            from.press(forDuration: 0.06, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.07)
        }
        XCTFail("Could not reach \(id). " + app.debugDescription, file: file, line: line)
    }
}
