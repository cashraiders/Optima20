import XCTest
@testable import cruiseshipmanager

@MainActor
final class DispatchIntegrationTests: XCTestCase {
    private func archive(_ run: (WakeLedgerStore, UserDefaults, URL) async throws -> Void) async throws {
        let id = "DispatchTests." + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: id))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        defer {
            preferences.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: directory)
        }
        try await run(WakeLedgerStore(defaults: preferences, archiveURL: directory), preferences, directory)
    }

    private func activate(_ ledger: WakeLedgerStore) throws {
        try ledger.postStation(ShoreStation.initial(ledger.active), at: \.shore, basedOn: ledger.active)
        try ledger.postStation(RosterStation.initial(ledger.active), at: \.roster, basedOn: ledger.active)
        try ledger.postStation(PlantStation.initial(ledger.active), at: \.plant, basedOn: ledger.active)
        try ledger.postStation(HotelStation.initial(ledger.active), at: \.hotel, basedOn: ledger.active)
        try ledger.postStation(GalleyStation.initial(ledger.active), at: \.galley, basedOn: ledger.active)
    }

    func testFourRoutesFourteenWatchesAllFiveDesks() async throws {
        try await archive { store, defaults, directory in
            for (index, route) in WakeRoute.allCases.enumerated() {
                XCTAssertTrue(store.createVoyage(name: "Crew \(index)", route: route, days: 14, seed: UInt64(index)))
                try activate(store)
                for day in 1...14 {
                    let free = try XCTUnwrap(store.active.pendingIncident?.options.first { $0.cost == 0 })
                    XCTAssertTrue(store.resolveIncident(free.id))
                    let watch = store.active.forecast
                    XCTAssertEqual(watch.offices.lines.count, 5)
                    XCTAssertEqual(watch.reserveAfterClose, store.active.cash - watch.charge)
                    let charge = watch.offices.service + watch.offices.extra
                    XCTAssertEqual(watch.charge, charge)
                    XCTAssertEqual(watch.offices, store.active.settlement())
                    if day == 1 || day == 13 {
                        let trial = DispatchHorizon(source: store.active).calculate()
                        let options = WakeServicePlanner.compare(store.active, limits: .init(crew: 28, allowance: 4000), priority: .reserve)
                        let baseline = try XCTUnwrap(options.first)
                        XCTAssertEqual(trial.map(\.balance), baseline.outlook.map(\.closingReserve))
                        XCTAssertEqual(trial.map(\.mood), baseline.outlook.map(\.mood))
                        let graph = WakePlotLedger.reserveLine(aboard: store.active, allowance: 0)
                        XCTAssertEqual(Array(graph.dropFirst().map(\.amount)), trial.map(\.balance))
                        let buffered = DispatchHorizon(source: store.active, buffer: 500).calculate()
                        let trace = WakePlotLedger.applyingContingency(500, to: graph)
                        XCTAssertEqual(Array(trace.dropFirst().map(\.amount)), buffered.map(\.balance))
                    }
                    guard store.advanceWatch() else {
                        XCTFail("\(route), day \(day): \(store.storageNotice ?? "unexplained refusal")")
                        return
                    }
                    XCTAssertEqual(store.active.cash, watch.reserveAfterClose)
                    XCTAssertEqual(store.active.mood, watch.moodAfterClose)
                    XCTAssertEqual(store.active.dispatchLog?.last, watch.offices)
                    XCTAssertEqual(store.active.roster?.log.count, day)
                    XCTAssertEqual(store.active.shore?.calls.count, day)
                    XCTAssertEqual(store.active.plant?.log.count, day)
                    XCTAssertEqual(store.active.hotel?.reviews.count, day)
                    XCTAssertEqual(WakeLedgerStore(defaults: defaults, archiveURL: directory).active, store.active)
                }
                XCTAssertFalse(store.advanceWatch())
                XCTAssertEqual(store.active.forecast.charge, 0)
                XCTAssertEqual(store.active.dispatchLog?.count, 14)
                let log = try XCTUnwrap(store.active.dispatchLog)
                let paid = ShipOffice.allCases.reduce(0) { $0 + OfficeStatement(office: $1, reports: log).totals().expense }
                XCTAssertEqual(paid, log.reduce(0) { $0 + $1.extra })
                XCTAssertTrue(OfficeStatement.report(log, for: store.active).contains("Day 14"))
            }
            let exported = try await store.exportData()
            let book = try WakeTransferBook.decode(exported)
            let saved = store.active
            try store.resetArchive()
            try await store.importBook(book)
            XCTAssertEqual(store.active, saved)
            XCTAssertEqual(store.voyages.count, 5)
        }
    }

    func testPreferencesAreAtomicAndIndependentOfDepartmentCommands() async throws {
        try await archive { store, _, _ in
            let original = store.active
            try store.postStation(RosterStation.initial(original), at: \.roster, basedOn: original)
            XCTAssertThrowsError(try store.postStation(ShoreStation.initial(original), at: \.shore, basedOn: original))
            XCTAssertTrue(store.setAllocation(for: .pools, crew: 5, budget: 500))
            try store.reviseOrders(redo: false)
            XCTAssertFalse(store.active.runningOffices)
            XCTAssertEqual(store.active.allocatedCrew, 26)
            XCTAssertTrue(store.undoEdit())
            try store.reviseOrders(redo: true)
            XCTAssertTrue(store.active.runningOffices)
            XCTAssertEqual(store.active.allocatedCrew, 25)
            XCTAssertTrue(store.redoEdit())
            try store.reviseOrders(redo: false)
            try store.postStation(GalleyStation.initial(store.active), at: \.galley, basedOn: store.active)
            XCTAssertFalse(store.canRepostOrders)
            let first = try XCTUnwrap(store.active.pendingIncident?.options.first)
            XCTAssertTrue(store.resolveIncident(first.id))
            XCTAssertThrowsError(try store.reviseOrders(redo: false))
            XCTAssertTrue(store.advanceWatch())
            try store.postStation(HotelStation.initial(store.active), at: \.hotel, basedOn: store.active)
            XCTAssertEqual(store.active.settlement().lines.count, 2)
            XCTAssertEqual(store.active.dispatchLog?.first?.lines.count, 1)
        }
    }

    func testUnfundedWatchNeverCreatesMoneyOrFreeMood() async throws {
        let offers = zip(ShipOffice.allCases, [0, 5, 5, 13, 179]).map { ($0, StationOutcome(cost: $1, mood: 2, summary: "Quote")) }
        for available in -2...224 {
            let entries = OfficeReceipt.distribute(offers, available: available)
            XCTAssertEqual(entries.reduce(0) { $0 + $1.paid }, max(0, min(202, available)))
            for entry in entries {
                try entry.verify()
                XCTAssertEqual(entry.effect, entry.paid < entry.quote.cost ? -1 : 2)
            }
        }
        XCTAssertEqual(OfficeReceipt.distribute([], available: 30), [])
        try await archive { store, _, _ in
            try activate(store)
            var day = store.active
            day.cash = day.plannedSpend + 1
            let bill = day.settlement()
            XCTAssertEqual(bill.extra, 1)
            XCTAssertGreaterThan(bill.shortfall, 0)
            XCTAssertEqual(day.forecast.reserveAfterClose, 0)
            var scenario = DispatchHorizon(source: day)
            scenario.buffer = 500
            let rows = scenario.calculate()
            XCTAssertEqual(rows.first?.balance, 0)
            XCTAssertLessThan(scenario.slack(rows), 0)
            XCTAssertTrue(scenario.firstConcern(rows).contains("Day 1"))
        }
    }

    func testInvalidOfficeArchivesAndStaleResultsAreRejected() async throws {
        try await archive { store, _, _ in
            let old = try JSONEncoder().encode(store.active)
            XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("dispatchLog"))
            let loaded = try JSONDecoder().decode(WakeVoyage.self, from: old)
            XCTAssertNil(loaded.roster)
            XCTAssertEqual(loaded.forecast.charge, 3_000)
            try activate(store)
            var broken = try XCTUnwrap(store.active.shore)
            broken.delay = Int.max
            XCTAssertThrowsError(try store.postStation(broken, at: \.shore, basedOn: store.active))
            XCTAssertNotEqual(store.active.shore, broken)
            var counterfeit = store.active
            counterfeit.roster?.crew[0].nights = Int.min
            XCTAssertThrowsError(try counterfeit.validateRecord())
            counterfeit = store.active
            counterfeit.dispatchLog = [store.active.settlement()]
            XCTAssertThrowsError(try counterfeit.validateRecord())
            let response = try XCTUnwrap(store.active.pendingIncident?.options.first)
            XCTAssertTrue(store.resolveIncident(response.id))
            XCTAssertTrue(store.advanceWatch())
            counterfeit = store.active
            let actual = try XCTUnwrap(counterfeit.dispatchLog?.first)
            counterfeit.dispatchLog = nil
            XCTAssertThrowsError(try counterfeit.validateRecord())
            counterfeit.dispatchLog = [.init(day: 1, service: 0, lines: actual.lines)]
            XCTAssertThrowsError(try counterfeit.validateRecord())
            counterfeit.dispatchLog = [.init(day: 1, service: actual.service, lines: actual.lines + actual.lines)]
            XCTAssertThrowsError(try counterfeit.validateRecord())
        }
    }

    func testOfficeWriteFailureDoesNotPublishNewState() async throws {
        try await archive { store, _, location in
            let before = store.active
            let alternate = location.appendingPathExtension("moved")
            try FileManager.default.moveItem(at: location, to: alternate)
            defer { try? FileManager.default.removeItem(at: alternate) }
            try Data([0]).write(to: location)
            XCTAssertThrowsError(try store.postStation(HotelStation.initial(before), at: \.hotel, basedOn: before))
            XCTAssertEqual(store.active, before)
            XCTAssertFalse(store.canWithdrawOrders)
        }
    }
}

extension DispatchIntegrationTests {
    func testReopenedPassageStatementsReconcileWithEveryStation() async throws {
        try await archive { store, defaults, directory in
            try activate(store)
            let plant = try XCTUnwrap(store.active.plant)
            let engineering = PlantPassageProjection.run(plant, voyage: store.active, strategy: .posted, contingency: .routine)
            XCTAssertTrue(OfficeStatement(office: .galley, reports: []).entries().isEmpty)
            XCTAssertNil(GalleyTrend(receipts: []).costPerCover())
            while !store.active.isComplete {
                let choice = try XCTUnwrap(store.active.pendingIncident?.options.first { $0.cost == 0 })
                XCTAssertTrue(store.resolveIncident(choice.id))
                guard store.advanceWatch() else { return XCTFail(store.storageNotice ?? "Could not close the watch") }
            }
            let voyage = WakeLedgerStore(defaults: defaults, archiveURL: directory).active
            XCTAssertEqual(voyage, store.active)
            let hotel = try XCTUnwrap(voyage.hotel)
            let receipts = try XCTUnwrap(voyage.galley?.receipts)
            let meals = GalleyTrend(receipts: receipts)
            let log = try XCTUnwrap(voyage.dispatchLog)
            let guestAccount = OfficeStatement(office: .hotel, reports: log)
            let kitchen = OfficeStatement(office: .galley, reports: log)
            XCTAssertEqual(guestAccount.totals().expense + guestAccount.totals().lost, hotel.lifetimeTotals().expense)
            XCTAssertEqual(kitchen.totals().expense + kitchen.totals().lost, meals.totals().expenses)
            for group in HotelParty.allCases {
                XCTAssertEqual(hotel.reviewTrend(group), hotel.reviews.compactMap { $0.ratings[group] })
            }
            XCTAssertEqual(meals.wasteTotals().stock, receipts.reduce(0) { $0 + $1.stockWaste })
            XCTAssertEqual(meals.largestWriteOff()?.stockWaste ?? 0, receipts.map(\.stockWaste).max())
            let lastMeal = try XCTUnwrap(receipts.last)
            let priorMeal = try XCTUnwrap(receipts.dropLast().last)
            XCTAssertEqual(meals.latestChange(), lastMeal.fulfillment() - priorMeal.fulfillment())
            let perPlate = try XCTUnwrap(meals.costPerCover())
            XCTAssertEqual(perPlate * Double(meals.totals().covers), Double(meals.totals().expenses), accuracy: 1e-8)
            for office in DeskDivision.service.offices {
                let summary = OfficeStatement(office: office, reports: log)
                let first = try XCTUnwrap(summary.entries().first)
                let last = try XCTUnwrap(summary.entries().last)
                let delta = last.line.paid - first.line.paid
                let change = delta == 0 ? "Unchanged" : (delta > 0 ? "Up" : "Down")
                XCTAssertTrue(summary.trend().hasPrefix(change))
                XCTAssertTrue(summary.trend().hasSuffix("since day 1"))
            }
            let records = try XCTUnwrap(voyage.plant?.log)
            XCTAssertEqual(engineering.rows, records)
            XCTAssertEqual(engineering.projectedOutlay(), records.reduce(0) { $0 + $1.cost })
            XCTAssertEqual(engineering.affectedWatches(), records.filter { $0.mood < 0 }.count)
            XCTAssertEqual(engineering.maintenanceHours(), records.reduce(0) { $0 + $1.workshopHours })
            XCTAssertEqual(engineering.minimumFresh(), records.map(\.fresh).min())
            let totalMiles = records.reduce(0) { $0 + $1.miles }
            XCTAssertEqual(try XCTUnwrap(engineering.fuelPerMile()) * Double(totalMiles),
                           Double(records.reduce(0) { $0 + $1.burnt }), accuracy: 1e-7)
        }
    }

    func testHotelPriorityOrdersSurvivePostingUndoAndArchiveRoundTrip() async throws {
        try await archive { store, defaults, directory in
            let voyage = store.active
            var hotel = HotelStation.initial(voyage)
            let parties: [HotelParty] = [.families, .explorers]
            for group in parties {
                let order = HotelTrayOrder(party: group, style: .continental, delivery: .door, quantity: 1)
                XCTAssertTrue(hotel.breakfast.write(order, voyage: voyage, manifest: hotel.manifest))
                XCTAssertTrue(hotel.programs.book(1, for: group, at: .theater, manifest: hotel.manifest, voyage: voyage))
            }
            let original = hotel
            try store.postStation(original, at: \.hotel, basedOn: voyage)
            XCTAssertTrue(hotel.breakfast.advance(.explorers))
            XCTAssertTrue(hotel.programs.givePrecedence(.explorers, at: .theater))
            XCTAssertFalse(hotel.breakfast.advance(.explorers))
            XCTAssertFalse(hotel.programs.givePrecedence(.explorers, at: .theater))
            try store.postStation(hotel, at: \.hotel, basedOn: store.active)
            try store.reviseOrders(redo: false)
            XCTAssertEqual(store.active.hotel, original)
            try store.reviseOrders(redo: true)
            let restored = WakeLedgerStore(defaults: defaults, archiveURL: directory)
            XCTAssertEqual(restored.active.hotel?.breakfast.standing.map(\.party), Array(parties.reversed()))
            XCTAssertEqual(restored.active.hotel, hotel)
            var duty = RosterStation.initial(voyage)
            duty.requests[1] = DutyRequest(rest: true, trade: .dining)
            XCTAssertThrowsError(try restored.postStation(duty, at: \.roster, basedOn: restored.active))
            XCTAssertNil(restored.active.roster)
        }
    }
}
