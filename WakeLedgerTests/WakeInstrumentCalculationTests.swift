import XCTest
@testable import cruiseshipmanager

@MainActor
final class WakeInstrumentCalculationTests: XCTestCase {
    func testContingencyUsesOnlyRemainingDaysAndCannotSpendBelowZero() {
        var voyage = WakeVoyage.embark(name: "Estuary", route: .nordic, days: 7)
        voyage.day = 6
        voyage.cash = 6_050
        let line = WakePlotLedger.reserveLine(aboard: voyage, allowance: 100)
        XCTAssertEqual(line.map(\.caption), ["Now", "Day 6", "Day 7"])
        XCTAssertEqual(line.map(\.amount), [6050, 2950, 0])
        XCTAssertEqual(line.map(\.reference), [6050, 3050, 50])
        voyage.isComplete = true
        XCTAssertEqual(WakePlotLedger.reserveLine(aboard: voyage, allowance: 100).map(\.amount), [6050])
    }

    func testHistoryReconstructsOpeningAndIncludesAnOpenWatch() {
        var voyage = WakeVoyage.embark(name: "Estuary", route: .nordic, days: 3)
        voyage.history += [
            .init(day: 1, kind: .incident, title: "Laundry", detail: "Paid", cashDelta: -100, moodDelta: 1),
            .init(day: 1, kind: .watch, title: "Closed", detail: "Staffed", cashDelta: -3000, moodDelta: 2),
            .init(day: 2, kind: .incident, title: "Pool", detail: "Held", moodDelta: -3)
        ]
        voyage.cash = 8900
        voyage.mood = 82
        voyage.day = 2
        let days = WakePlotLedger.recordedDays(aboard: voyage)
        XCTAssertEqual(days, [.init(day: 1, reserve: 8900, mood: 85, outlay: 3100, responses: 1),
                              .init(day: 2, reserve: 8900, mood: 82, outlay: 0, responses: 1)])
        XCTAssertEqual(WakePlotLedger.historyLine(days, measure: .mood).map(\.amount), [85,82])
        XCTAssertEqual(WakePlotLedger.historyLine(days, measure: .reserve).map(\.amount), [8900,8900])
    }

    func testProjectionControlsClampAfterPassageChange() {
        let model = WakeProjectionModel()
        for _ in 0..<12 { model.adjustAllowance(100) }
        XCTAssertEqual(model.allowance, 1_000)
        model.adjustAllowance(-2_000)
        XCTAssertEqual(model.allowance, 0)
        model.inspected = 7
        XCTAssertEqual(model.index(in: [.init(caption: "Now", amount: 0)]), 0)
    }
}
