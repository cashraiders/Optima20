import XCTest
@testable import cruiseshipmanager

@MainActor
final class CaptainTests: XCTestCase {
    private func run(_ body: (WakeLedgerStore, UserDefaults, URL) async throws -> Void) async throws {
        let suite = "CharterTests." + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { preferences.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: directory) }
        try await body(.init(defaults: preferences, archiveURL: directory), preferences, directory)
    }

    private func activate(_ ledger: WakeLedgerStore) throws {
        var bundle = ServiceBundle(ledger.active)
        bundle.dailyLimit = 2200
        bundle.select(.complete)
        let estimate = bundle.today()
        XCTAssertEqual(estimate.forecast.offices.lines.count, 12)
        XCTAssertLessThanOrEqual(estimate.estimate(), 1000)
        XCTAssertNil(estimate.blockReason())
        try ledger.postBundle(bundle)
        XCTAssertEqual(ledger.active.forecast.offices, estimate.forecast.offices)
    }

    func testAllTwelveOfficesThroughFourRoutesCompareEveryCharterClose() async throws {
        try await run { ledger, defaults, directory in
            for (i, route) in WakeRoute.allCases.enumerated() {
                XCTAssertTrue(ledger.createVoyage(name: "Expedition \(i)", route: route, days: 14, seed: UInt64(414 + i)))
                try activate(ledger)
                var charter = SailingCharter(terms: CharterStyle.fleet.draft(for: ledger.active))
                charter.calendar.fill(.call, with: .fitting, voyage: ledger.active)
                charter.calendar.fill(.sea, with: .conserve, voyage: ledger.active)
                try ledger.postCharter(charter, basedOn: ledger.active)
                let trial = CharterTrial.run(voyage: ledger.active, charter: charter, course: .calendar, policy: .free)
                XCTAssertEqual(trial.remaining().count, 14)
                let future = ledger.active
                for day in 1...14 {
                    let policy = try XCTUnwrap(trial.decisions[day])
                    XCTAssertTrue(ledger.resolveIncident(policy.id))
                    let watch = ledger.active.forecast
                    XCTAssertEqual(watch.offices.lines.count, 12)
                    XCTAssertEqual(watch.moodAfterClose, trial.result.grades[day-1].watch.mood)
                    XCTAssertEqual(watch.reserveAfterClose, trial.result.grades[day-1].watch.reserve)
                    guard ledger.advanceWatch() else { return XCTFail("Day \(day) \(route) · \(ledger.storageNotice ?? "could not close")") }
                    let reopened = WakeLedgerStore(defaults: defaults, archiveURL: directory)
                    XCTAssertEqual(reopened.active, ledger.active)
                    XCTAssertEqual(reopened.active.charter?.log.last, trial.result.grades[day-1].watch)
                    XCTAssertEqual(reopened.active.dispatchLog?.last, watch.offices)
                    XCTAssertEqual(reopened.active.press?.log.count, day)
                    XCTAssertEqual(reopened.active.eco?.log.count, day)
                    XCTAssertEqual(reopened.active.survey?.log.count, day)
                    XCTAssertEqual(reopened.active.market?.log.count, day)
                    XCTAssertEqual(reopened.active.freight?.log.count, day)
                    XCTAssertEqual(reopened.active.stage?.log.count, day)
                    XCTAssertEqual(reopened.active.club?.log.count, day)
                    if let order = charter.calendar.order(day + 1) { XCTAssertEqual(ledger.active.allocations, order.plan) }
                }
                let actual = try XCTUnwrap(ledger.active.charter)
                XCTAssertTrue(actual.calendar.orders.isEmpty)
                XCTAssertEqual(CharterScore(actual).points(), trial.result.points())
                XCTAssertEqual(ledger.active.cash, trial.balance())
                XCTAssertTrue(ledger.active.isComplete)
                XCTAssertEqual(future.charter?.log.count, 0)
                XCTAssertThrowsError(try ledger.postCharter(nil, basedOn: ledger.active))
                XCTAssertNil(actual.nextGrade(ledger.active))
            }
            let bytes = try await ledger.exportData()
            let book = try WakeTransferBook.decode(bytes)
            let expected = ledger.active
            try ledger.resetArchive()
            try await ledger.importBook(book)
            XCTAssertEqual(ledger.active, expected)
            XCTAssertEqual(ledger.voyages.count, 5)
        }
    }

    func testBundleAtomicUndoAndNoOverwriteOfEditedDesk() async throws {
        try await run { ledger, defaults, directory in
            let original = ledger.active
            let previous = try JSONEncoder().encode(original)
            let data = try XCTUnwrap(try JSONSerialization.jsonObject(with: previous) as? [String:Any])
            XCTAssertNil(data["charter"])
            XCTAssertNil(data["extensionFile"])
            XCTAssertEqual(try JSONDecoder().decode(WakeVoyage.self, from: previous), original)
            var press = PressStation.initial(original)
            press.delivery.copies = 60
            try ledger.postStation(press, at: \.press, basedOn: original)
            let changed = ledger.active
            let stale = ServiceBundle(original)
            XCTAssertThrowsError(try ledger.postBundle(stale))
            try activate(ledger)
            XCTAssertEqual(ledger.active.press, press)
            let current = ledger.active
            try ledger.reviseOrders(redo: false)
            XCTAssertEqual(ledger.active, changed)
            try ledger.reviseOrders(redo: true)
            XCTAssertEqual(ledger.active, current)
            XCTAssertEqual(WakeLedgerStore(defaults: defaults, archiveURL: directory).active, current)
            try ledger.reviseOrders(redo: false)
            try ledger.reviseOrders(redo: false)
            XCTAssertEqual(ledger.active, original)
        }
    }

    func testPlannerRespectsPinsCapsAndOccupiedDivisions() async throws {
        try await run { ledger, _, _ in
            let voyage = ledger.active
            var bundle = ServiceBundle(voyage)
            XCTAssertNotNil(bundle.selectionWarning())
            bundle.require(.stage)
            bundle.toggle(.stage)
            bundle.select(.research)
            XCTAssertTrue(bundle.selected.contains(.stage))
            XCTAssertEqual(bundle.lockedNames(), [ShipOffice.stage.rawValue])
            bundle.chooseDivision(.trade)
            XCTAssertTrue(bundle.selected.contains(.market))
            bundle.chooseDivision(.trade)
            XCTAssertFalse(bundle.selected.contains(.market))
            bundle.dailyLimit = 0
            XCTAssertGreaterThan(bundle.today().overrun(), 0)
            XCTAssertThrowsError(try ledger.postBundle(bundle))
            bundle.dailyLimit = 1000
            bundle.includeAllDivisions = true
            for aim in BundleObjective.allCases {
                let algorithm = BundleSearch(draft: bundle, objective: aim)
                let result = algorithm.suggest()
                XCTAssertNil(result.blockReason())
                XCTAssertEqual(result.bundle.divisionCount(), 4)
                XCTAssertTrue(result.bundle.required.isSubset(of: result.bundle.selected))
                XCTAssertNotNil(result.line(.stage))
                XCTAssertFalse(result.orderNames().isEmpty)
                XCTAssertTrue(result.summary().contains("today"))
                XCTAssertTrue(result.shiftedOrders().isEmpty)
                XCTAssertEqual(result.delta(), result.estimate())
                XCTAssertEqual(algorithm.suggest().bundle, result.bundle)
                if let top = result.topContributor() { XCTAssertGreaterThan(top.effect, 0) }
            }
            bundle.require(.stage)
            XCTAssertEqual(bundle.required, [])
            bundle.reset()
            for group in ServiceCollection.allCases {
                bundle.select(group)
                XCTAssertEqual(bundle.selected, group.roster())
                XCTAssertFalse(group.description(posted: []).isEmpty)
                let view = BundleOutlook(bundle, buffer: 500)
                XCTAssertGreaterThan(view.totalFees(), 0)
                XCTAssertNotNil(view.mostExpensiveDay())
                XCTAssertTrue(view.report().contains("Day 7"))
                if let shortage = view.firstUnfunded() { XCTAssertLessThanOrEqual(shortage, 7) }
            }
        }
    }

    func testCharterLocksTermsAfterFirstCloseAndRejectsTamper() async throws {
        try await run { ledger, _, _ in
            let initial = ledger.active
            var contract = SailingCharter(terms: CharterStyle.culture.draft(for: initial))
            contract.terms.include(.savings)
            try ledger.postCharter(contract, basedOn: initial)
            XCTAssertThrowsError(try ledger.postCharter(nil, basedOn: initial))
            try ledger.postCharter(nil, basedOn: ledger.active)
            XCTAssertEqual(initial, ledger.active)
            try ledger.postCharter(contract, basedOn: ledger.active)
            XCTAssertTrue(ledger.resolveIncident(try XCTUnwrap(initial.pendingIncident?.options.first).id))
            XCTAssertTrue(ledger.advanceWatch())
            XCTAssertThrowsError(try ledger.postCharter(nil, basedOn: ledger.active))
            var changed = try XCTUnwrap(ledger.active.charter)
            changed.terms.adjustDifficulty(1)
            XCTAssertThrowsError(try ledger.postCharter(changed, basedOn: ledger.active))
            var genuine = try XCTUnwrap(ledger.active.charter)
            genuine.calendar.fill(.every, with: .offshore, voyage: ledger.active)
            try ledger.postCharter(genuine, basedOn: ledger.active)
            var damaged = ledger.active
            damaged.charter?.terms.goals[0].rank = Int.max
            XCTAssertThrowsError(try damaged.validateRecord())
            damaged = ledger.active
            damaged.charter?.terms.goals.append(contract.terms.goals[0])
            XCTAssertThrowsError(try damaged.validateRecord())
            damaged = ledger.active
            var order = try XCTUnwrap(genuine.calendar.orders.first)
            order.plan[.crew]?.crew = Int.max
            damaged.charter?.calendar.set(order)
            XCTAssertThrowsError(try damaged.validateRecord())
            damaged = ledger.active
            damaged.extensionFile = .posted(.init())
            XCTAssertThrowsError(try damaged.validateRecord())
        }
    }

    func testCalendarPricingInheritanceAndBudgetTransfer() async throws {
        try await run { ledger, _, _ in
            XCTAssertTrue(ledger.savePlan())
            let voyage = ledger.active
            var schedule = WatchCalendar()
            XCTAssertNil(schedule.makeOrder(.fixed, 1, voyage))
            for source in WatchTemplate.choices(voyage) {
                for selection in WatchSelection.allCases {
                    schedule.fill(selection, with: source, voyage: voyage)
                    XCTAssertTrue(schedule.orders.allSatisfy { WakeVoyage.validPlan($0.plan) })
                    schedule.clear(selection, voyage: voyage)
                    XCTAssertTrue(schedule.orders.isEmpty)
                }
            }
            schedule.fill(.every, with: .fixed, voyage: voyage)
            let first = try XCTUnwrap(schedule.order(2))
            XCTAssertEqual(first.cost(), 3000)
            let moved = try XCTUnwrap(first.moving(from: .dining, to: .crew, crew: 1, budget: 50))
            XCTAssertEqual(moved.cost(), first.cost())
            XCTAssertEqual(moved.crew(), first.crew())
            XCTAssertNil(first.adding(.crew, crew: 20, money: 0))
            XCTAssertNil(first.moving(from: .dining, to: .crew, crew: 6, budget: 900))
            XCTAssertNotEqual(moved.summary(), first.summary())
            XCTAssertLessThanOrEqual(moved.lowestCoverage(in: voyage).1, 100)
            schedule.set(moved)
            schedule.flipLock(4)
            let copy = schedule
            schedule.repeatPlan(2, selection: .every, voyage: voyage)
            XCTAssertEqual(schedule.order(4)?.plan, first.plan)
            XCTAssertFalse(schedule.changeDays(from: copy, voyage: voyage).contains(4))
            XCTAssertEqual(schedule.order(5)?.plan, moved.plan)
            schedule.drop(3)
            XCTAssertEqual(schedule.inherited(day: 3, voyage: voyage), moved.plan)
            XCTAssertEqual(schedule.expenditure(voyage), 21_000)
            XCTAssertTrue(schedule.report(voyage).contains("Day 2"))
            var charter = SailingCharter(terms: CharterStyle.guest.draft(for: voyage))
            schedule.fill(.sea, with: .conserve, voyage: voyage)
            charter.calendar = schedule
            try ledger.postCharter(charter, basedOn: voyage)
            let outlook = DispatchHorizon(source: ledger.active, buffer: 150).calculate()
            let graph = WakePlotLedger.reserveLine(aboard: ledger.active, allowance: 150)
            XCTAssertEqual(outlook.map(\.balance), graph.dropFirst().map(\.amount))
        }
    }
}


final class CharterStrategyTests: XCTestCase {
    let source = WakeVoyage.embark(name: "Morning star", route: .aegean, days: 7, seed: 414)

    func testEveryGoalScorecardAndCostBreakdown() throws {
        for style in CharterStyle.allCases {
            var terms = style.draft(for: source)
            for metric in terms.unselected().prefix(2) { terms.include(metric) }
            terms.adjustDifficulty(8)
            try terms.validate(in: source)
            terms.remove(terms.primary)
            try terms.validate(in: source)
            XCTAssertFalse(terms.brief().isEmpty)
            let draft = SailingCharter(terms: terms)
            let day = try XCTUnwrap(draft.nextGrade(source))
            XCTAssertEqual(day.id, 1)
            XCTAssertFalse(terms.feasibility(source).contains(""))
            let trial = CharterTrial.run(voyage: source, charter: draft, course: .alternate, policy: .generous)
            let score = trial.result
            let report = CharterDebrief(grades: score.grades)
            XCTAssertEqual(score.totalOutlay(), source.cash - trial.balance())
            XCTAssertTrue(score.pointReport(voyage: source.name).contains(terms.name))
            XCTAssertEqual(score.gradeRange().upperBound, score.average())
            XCTAssertEqual(score.gradeRange().lowerBound, score.average())
            XCTAssertLessThanOrEqual(score.longestRun(), score.grades.filter { $0.perfect }.count)
            XCTAssertFalse(score.standing().isEmpty)
            XCTAssertEqual(score.grades.count, 7)
            for medal in CharterMedal.allCases {
                XCTAssertEqual(score.outlook(medal) == "Secured", score.average() >= medal.rawValue)
            }
            if let miss = score.mostExpensiveMiss() { XCTAssertGreaterThan(score.lostPoints(miss), 0) }
            XCTAssertEqual(report.filter(metric: nil, failures: false).count, 7)
            XCTAssertTrue(report.filter(metric: nil, failures: true).allSatisfy { !$0.perfect })
            XCTAssertTrue(report.fundedOfficeRanking().isEmpty)
            XCTAssertTrue(report.reliefPriority().allSatisfy { report.meanCoverage($0) <= 100 })
            XCTAssertEqual(CharterExpense.allCases.reduce(0) { $0 + report.spending($1) }, score.totalOutlay())
            for category in CharterExpense.allCases {
                XCTAssertLessThanOrEqual(report.share(category), 100)
                XCTAssertEqual(report.peakExpense(category) == nil, report.spending(category) == 0)
            }
            for goal in terms.goals {
                let key = goal.metric
                XCTAssertFalse(key.definition(flagship: terms.flagship).isEmpty)
                XCTAssertFalse(key.suggestion(day.watch, flagship: terms.flagship).isEmpty)
                XCTAssertEqual(report.curve(key).count, 7)
                XCTAssertLessThanOrEqual(report.streak(key), score.successes(key))
                XCTAssertEqual(score.successes(key) + trial.missedDays(key).count, 7)
                XCTAssertFalse(report.trend(key).isEmpty)
                if let miss = report.worstGap(key) {
                    XCTAssertFalse(miss.perfect)
                    XCTAssertFalse(miss.priorities(terms: terms).isEmpty)
                    XCTAssertGreaterThan(try XCTUnwrap(miss.flag(key)).gap(), 0)
                }
            }
        }
    }

    func testTrialComparesCoursesAndResponsePoliciesWithoutTouchingShip() throws {
        var voyage = source
        let first = WakeScenarioIndex.openingAlert(for: voyage)
        voyage.presentedIncidents.insert(first.id)
        voyage.pendingIncident = first
        voyage.press = .initial(voyage)
        var terms = CharterStyle.culture.draft(for: voyage)
        terms.include(.savings)
        terms.include(.floor)
        terms.flagship = .press
        let draft = SailingCharter(terms: terms)
        let model = CharterComparison(voyage: voyage, draft: draft, policy: .balanced)
        let candidates = model.candidates()
        XCTAssertEqual(candidates.count, 4)
        let outcomes = model.policySpread()
        XCTAssertEqual(outcomes.count, 3)
        let baseline = try XCTUnwrap(outcomes.first)
        XCTAssertEqual(baseline.incidentBill(), 0)
        XCTAssertEqual(baseline.decisions.count, 7)
        let review = CharterDebrief(grades: baseline.result.grades)
        XCTAssertEqual(review.fundedOfficeRanking(), [.press])
        XCTAssertEqual(review.officeImpact(.press).days, 7)
        XCTAssertEqual(review.grades.first?.watch.missingDivisions().count, 3)
        for sort in CoursePriority.allCases {
            let ordered = candidates.sorted(by: sort.before)
            XCTAssertEqual(ordered.count, 4)
            let best = try XCTUnwrap(ordered.first)
            XCTAssertFalse(best.taskList().isEmpty)
            XCTAssertFalse(best.advantage(over: baseline).isEmpty)
            XCTAssertTrue(best.report(voyage).contains("Day 7"))
            XCTAssertEqual(best.unfilled() == 0, best.result.firstShortfall() == nil)
            XCTAssertLessThanOrEqual(best.pointsPerDay(), terms.totalWeight())
            XCTAssertLessThanOrEqual(try XCTUnwrap(best.worstDay()).earned(), best.pointsPerDay())
        }
        XCTAssertEqual(voyage.pendingIncident, first)
        XCTAssertNil(voyage.charter)
        XCTAssertEqual(voyage.press?.log.count, 0)
    }
}
