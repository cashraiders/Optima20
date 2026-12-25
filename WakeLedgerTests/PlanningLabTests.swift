import XCTest
@testable import cruiseshipmanager

final class PlanningLabTests: XCTestCase {
    private func voyage() -> WakeVoyage {
        WakeVoyage.embark(name: "Planning watch", route: .riviera, days: 7, seed: 414)
    }

    func testEveryStrategyRespectsLimitsAndRemainsReproducible() {
        let baseline = voyage()
        for goal in WakePlanningPriority.allCases {
            for (crew, cash) in [(0, 0), (1, 50), (13, 1_779), (28, 4_000), (Int.max, Int.max)] {
                let limits = WakePlanningLimits(crew: crew, allowance: cash)
                let options = WakeServicePlanner.compare(baseline, limits: limits, priority: goal)
                let repeatRun = WakeServicePlanner.compare(baseline, limits: limits, priority: goal)
                XCTAssertEqual(options.count, 3)
                XCTAssertEqual(options[0].preview, baseline)
                XCTAssertEqual(options.map { $0.preview }, repeatRun.map { $0.preview })
                for option in options.dropFirst() {
                    XCTAssertTrue(limits.admits(option.preview))
                    XCTAssertTrue(WakeVoyage.validPlan(option.preview.allocations))
                }
            }
        }
        let negative = WakePlanningLimits(crew: .min, allowance: .min)
        XCTAssertEqual(negative.crew + negative.allowance, 0)
    }

    func testPrioritiesProduceRealTradeoffsAndReservePacesSupplies() {
        var baseline = voyage()
        baseline.cash = 2_100
        let limits = WakePlanningLimits(crew: 12, allowance: 1_800)
        let service = WakeServicePlanner.compare(baseline, limits: limits, priority: .service)[1].preview
        let weakest = WakeServicePlanner.compare(baseline, limits: limits, priority: .weakest)[1].preview
        let paced = WakeServicePlanner.compare(baseline, limits: limits, priority: .reserve)[1].preview
        XCTAssertGreaterThan(service.forecast.averageCoverage, weakest.forecast.averageCoverage)
        XCTAssertGreaterThan(weakest.forecast.weakestCoverage, service.forecast.weakestCoverage)
        XCTAssertLessThanOrEqual(paced.plannedSpend, baseline.cash / baseline.days)
        XCTAssertGreaterThan(paced.forecast.reserveAfterClose, service.forecast.reserveAfterClose)
    }

    func testOutlookAccountsForStrainAndInsufficientReserve() throws {
        var base = voyage()
        base.cash = 1_200
        base.allocations[.pools] = .init(crew: 0, budget: 0)
        let option = try XCTUnwrap(WakeServicePlanner.compare(base, limits: .init(crew: 12, allowance: 1_500),
                                                             priority: .weakest).first)
        var replay = base
        XCTAssertEqual(option.outlook.count, base.days)
        for row in option.outlook {
            let forecast = replay.forecast
            XCTAssertEqual(row.day, replay.day)
            XCTAssertEqual(row.cost, forecast.charge)
            XCTAssertEqual(row.mood, forecast.moodAfterClose)
            replay.recordServiceCarryover()
            XCTAssertEqual(row.handoverStrain, replay.carryover(for: row.weakest))
            replay.mood = forecast.moodAfterClose
            replay.cash = forecast.reserveAfterClose
            replay.day += 1
        }
        XCTAssertEqual(option.outlook.first?.cost, 1_200)
        XCTAssertEqual(option.outlook.last?.cost, 0)
        XCTAssertEqual(option.outlook.last?.handoverStrain, 3)
        base.isComplete = true
        XCTAssertTrue(WakeServicePlanner.compare(base, limits: .init(crew: 0, allowance: 0),
                                                priority: .reserve).allSatisfy { $0.outlook.isEmpty })
    }

    @MainActor
    func testPostingGeneratedPlanIsOneDurableUndoableEdit() throws {
        let name = "WakePlanningLabTests-" + UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        let store = WakeLedgerStore(defaults: defaults, archiveURL: directory)
        let opening = store.active
        let plan = WakeServicePlanner.compare(opening, limits: .init(crew: 15, allowance: 1_500), priority: .reserve)[1].preview.allocations
        XCTAssertTrue(store.commitPlan(plan))
        XCTAssertEqual(WakeLedgerStore(defaults: defaults, archiveURL: directory).active.allocations, plan)
        XCTAssertTrue(store.undoEdit())
        XCTAssertFalse(store.canUndo)
        XCTAssertEqual(store.active.allocations, opening.allocations)
        XCTAssertTrue(store.redoEdit())
        XCTAssertEqual(store.active.allocations, plan)
        XCTAssertFalse(store.commitPlan([:]))
        XCTAssertEqual(store.active.cash, opening.cash)
        XCTAssertEqual(store.active.history, opening.history)
    }
}
