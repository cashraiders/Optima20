import XCTest
@testable import cruiseshipmanager

final class TradeTests: XCTestCase {
    private func passage(_ route: WakeRoute = .riviera, days: Int = 7) -> WakeVoyage {
        WakeVoyage.embark(name: "Trading run", route: route, days: days, seed: 414)
    }

    func testDailyCapitalReconcilesThroughClearanceAndTerminal() throws {
        for route in [WakeRoute.riviera, .aegean, .adriatic, .nordic] {
            var voyage = passage(route, days: 14)
            var shop = MarketStation.initial(voyage)
            var shipper = FreightStation.initial(voyage)
            let capital = shop.stores.capital()
            for day in 1...14 {
                voyage.day = day
                shop.plan.campaign = MarketCampaign.allCases[day % 4]
                shop.plan.supplier = RetailSupplier.allCases[day % 3]
                shop.plan.wrap = day.isMultiple(of: 2)
                shop.plan.joinBonus = true
                shipper.plan.care.insurance = day.isMultiple(of: 2)
                let quote = shop.outcome(for: voyage)
                let fee = shipper.outcome(for: voyage)
                try shop.validate(for: voyage)
                try shipper.validate(for: voyage)
                shop.close(voyage)
                shipper.close(voyage)
                shop.close(voyage)
                shipper.close(voyage)
                let tally = try XCTUnwrap(shop.log.last)
                let cargo = try XCTUnwrap(shipper.log.last)
                XCTAssertEqual(quote, tally.stationQuote())
                XCTAssertEqual(fee, cargo.quote())
                XCTAssertLessThanOrEqual(shop.stores.usage(), MarketStores.capacity)
                XCTAssertEqual(shop.stores.capital(), capital + MarketReport(days: shop.log).results())
                XCTAssertTrue((0...100).contains(shipper.standing))
                XCTAssertTrue((0...16).contains(shipper.hold.used()))
                XCTAssertLessThanOrEqual(cargo.minutes(), cargo.shift.liftLimit(cargo.plan))
                for bay in FreightBay.allCases {
                    XCTAssertGreaterThanOrEqual(shipper.hold.free(bay), 0)
                    XCTAssertGreaterThanOrEqual(shipper.hold.spareWeight(bay), 0)
                }
                XCTAssertTrue((-4...2).contains(cargo.passengerEffect()))
                XCTAssertTrue((0...180).contains(quote.cost))
            }
            voyage.isComplete = true
            XCTAssertEqual(shop.stores.usage(), 0)
            XCTAssertEqual(shop.club.vouchers, 0)
            XCTAssertEqual(shipper.hold.used(), 0)
            let decoded = try JSONDecoder().decode(MarketStation.self, from: JSONEncoder().encode(shop))
            let restored = try JSONDecoder().decode(FreightStation.self, from: JSONEncoder().encode(shipper))
            try decoded.validate(for: voyage)
            try restored.validate(for: voyage)
            XCTAssertEqual(decoded, shop)
            XCTAssertEqual(restored, shipper)
            XCTAssertEqual(shop.outcome(for: voyage).cost, 0)
            XCTAssertEqual(shipper.outcome(for: voyage).cost, 0)
            try auditSales(shop.log)
            try auditTransfers(shipper.log)
        }
    }

    private func auditSales(_ rows: [MarketTally]) throws {
        let report = MarketReport(days: rows)
        XCTAssertEqual(report.cumulative().last, report.results())
        XCTAssertEqual(report.best()?.profit(), rows.map { $0.profit() }.max())
        XCTAssertGreaterThan(report.netSales(), 0)
        XCTAssertLessThanOrEqual(report.grossMargin(), 100)
        XCTAssertTrue(report.statement().contains("Day,Units"))
        for sort in RetailSort.allCases {
            let ordered = report.rank(sort)
            XCTAssertEqual(ordered.count, Merchandise.allCases.count)
            for item in ordered {
                XCTAssertTrue((0...100).contains(item.availability()))
                XCTAssertTrue((0...100).contains(item.conversion()))
                XCTAssertGreaterThanOrEqual(item.effectivePrice(), 0)
            }
        }
        for row in rows {
            XCTAssertTrue((0...100).contains(row.concentration()))
            XCTAssertFalse(row.operatingLeverage().isEmpty)
            for sale in row.sales {
                XCTAssertGreaterThanOrEqual(sale.lostSales(), 0)
                XCTAssertFalse(sale.explanation().isEmpty)
                XCTAssertLessThanOrEqual(sale.unitMargin(), sale.price)
            }
        }
    }

    private func auditTransfers(_ rows: [FreightReceipt]) throws {
        let report = FreightResults(rows: rows)
        XCTAssertLessThanOrEqual(report.utilization(), 100)
        XCTAssertLessThanOrEqual(report.punctuality() ?? 0, 100)
        XCTAssertLessThanOrEqual(report.peak()?.occupancy ?? 0, 16)
        XCTAssertLessThanOrEqual(report.exceptions().count, rows.count)
        XCTAssertTrue(report.statement().contains("Delivered"))
        XCTAssertGreaterThanOrEqual(report.expense(), report.storageExpense() + report.craneExpense() + report.totalDamages())
        XCTAssertGreaterThanOrEqual(report.shipFee(), 0)
        XCTAssertGreaterThanOrEqual(report.guestEffect(), -4 * rows.count)
        for kind in FreightKind.allCases {
            for cargo in report.contracts(kind) {
                let trace = report.trace(cargo.id)
                XCTAssertFalse(trace.isEmpty)
                XCTAssertTrue(trace.allSatisfy { $0.move.contract == cargo && !$0.move.ticket().isEmpty })
            }
        }
    }

    func testDisplayAllocationSupplyAndPriceCurvePreserveDraft() throws {
        var voyage = passage(.nordic)
        var shop = MarketStation.initial(voyage)
        let audience = MarketAudience(voyage)
        for item in Merchandise.allCases {
            XCTAssertNotNil(audience.strongest(item))
            shop.plan.clearShelf(item)
            XCTAssertEqual(shop.plan.display(item).slots, 0)
            shop.plan.update(.standard(item))
        }
        shop.plan.distributeEvenly()
        XCTAssertEqual(shop.plan.vacant, 0)
        shop.plan.leadWith(.shades)
        XCTAssertEqual(shop.plan.displays.first?.item, .shades)
        for goal in RetailGoal.allCases {
            let lab = RetailLab(station: shop, audience: audience, goal: goal)
            let arranged = lab.allocate()
            try arranged.plan.validate()
            XCTAssertEqual(arranged.plan.vacant, 0)
            XCTAssertEqual(lab.campaigns().count, 14)
            XCTAssertTrue(lab.campaigns().allSatisfy { !$0.plan.programNote().isEmpty })
            XCTAssertEqual(lab.contracts().count, 3)
            XCTAssertFalse(lab.roster().isEmpty)
            for item in Merchandise.allCases {
                let curve = lab.priceCurve(for: item)
                let best = try XCTUnwrap(curve.first)
                XCTAssertTrue(curve.allSatisfy { !goal.preferable($0.tally, to: best.tally) })
                XCTAssertFalse(best.changes(from: arranged.tally).isEmpty)
            }
            shop.plan.applyTargets(lab.demandToPier(buffer: 25))
            try shop.plan.validate()
        }
        let noPost = shop
        for traffic in RetailTraffic.allCases {
            let future = MarketProjection.predict(voyage, station: shop, traffic: traffic)
            XCTAssertEqual(future.rows.count, voyage.days)
            XCTAssertGreaterThanOrEqual(future.contributions(), 0)
            XCTAssertNotNil(future.lowCash())
            XCTAssertTrue(future.rows.allSatisfy { !$0.headline().isEmpty && !$0.queue.unspentCapacity().isEmpty })
            for item in Merchandise.allCases { XCTAssertGreaterThan(future.stockout(item) ?? 99, 0) }
        }
        XCTAssertEqual(noPost, shop)
        voyage.shore = ShoreStation()
        voyage.shore?.approach.berth = .launch
        let landing = TradeCall(voyage)
        XCTAssertNotNil(landing.restrictions())
        let invoice = MarketInvoice.quote(plan: shop.plan, stores: shop.stores, call: landing)
        XCTAssertEqual(invoice.charge, 0)
        XCTAssertFalse(invoice.constraint(shop.stores).isEmpty)
    }

    func testStressFrontierExcludesDominatedOptionsAndOverdrafts() throws {
        let voyage = passage()
        let shop = MarketStation.initial(voyage)
        let desk = RetailRiskDesk(shop, voyage: voyage)
        let choices = desk.alternatives()
        XCTAssertEqual(choices.count, 27)
        let baseline = RetailScenarios.evaluate(shop, audience: desk.audiences, label: "Initial")
        let frontier = desk.frontier()
        XCTAssertFalse(frontier.isEmpty)
        for option in frontier {
            XCTAssertFalse(choices.contains { $0.dominates(option) })
            XCTAssertTrue([0, 25, 50, 75, 100].contains(option.lossProbability()))
            XCTAssertLessThanOrEqual(option.downside(), option.weightedProfit())
            XCTAssertFalse(option.report().isEmpty)
            XCTAssertFalse(option.change(from: baseline).isEmpty)
            try option.plan.validate()
        }
        for objective in RetailTolerance.allCases {
            let list = desk.shortlist(frontier, tolerance: objective, floor: 70)
            XCTAssertTrue(list.allSatisfy { $0.minimumCash() >= 0 && $0.minimumService() >= 70 })
        }
        XCTAssertFalse(desk.cashGap(in: frontier, floor: 101).isEmpty)
    }

    func testBidSearchIsFeasibleAndLockedQuotesRespectNewAccess() throws {
        var voyage = passage()
        var desk = FreightStation.initial(voyage)
        let tender = try XCTUnwrap(desk.firstPickup(voyage))
        XCTAssertEqual(tender.offers.count, 6)
        for target in FreightTarget.allCases {
            let choice = tender.solve(target)
            XCTAssertFalse(choice.picks.isEmpty, choice.summary())
            desk.plan.commit(choice)
            XCTAssertTrue(choice.match(desk.plan))
            let queue = try XCTUnwrap(desk.firstPickup(voyage)).queue()
            XCTAssertEqual(queue.map(\.id), choice.picks.map(\.id))
            XCTAssertTrue(queue.allSatisfy { $0.action == .boarded })
            XCTAssertEqual(choice.minutes, queue.reduce(0) { $0 + $1.minutes })
            XCTAssertEqual(choice.volume, queue.reduce(0) { $0 + $1.contract.pallets })
            desk.plan.lockAccepted(queue)
            try desk.validate(for: voyage)
        }
        for offer in tender.offers {
            XCTAssertFalse(tender.advice(offer).isEmpty)
            XCTAssertFalse(offer.route(voyage).isEmpty)
            XCTAssertFalse(offer.kind.standards().isEmpty)
            guard let bay = tender.recommendedBay(offer) else { continue }
            desk.plan.book(offer, bay: bay)
            desk.plan.prioritize(offer.id)
            XCTAssertEqual(desk.plan.picks.first?.id, offer.id)
            desk.plan.withdraw(offer.id)
        }
        desk.plan.commit(tender.solve(.volume))
        voyage.shore = ShoreStation()
        voyage.shore?.approach.berth = .launch
        let rejected = desk.report(voyage)
        XCTAssertEqual(rejected.count(.boarded), 0)
        XCTAssertGreaterThan(rejected.count(.denied), 0)
        desk.plan.mode(.community)
        XCTAssertTrue(desk.plan.picks.isEmpty)
    }

    func testReturnsRemedyDelaysAndClaimsUseRealStackOrder() throws {
        var voyage = passage(.adriatic, days: 10)
        var desk = FreightStation.initial(voyage)
        desk.plan.extended = true
        desk.plan.care.insurance = true
        desk.plan.policy = .gentle
        desk.close(voyage)
        voyage.openNextWatch()
        let order = try XCTUnwrap(desk.hold.sortedByDue().last)
        XCTAssertGreaterThan(desk.hold.payload(), 0)
        XCTAssertGreaterThanOrEqual(desk.hold.blockedMinutes(), 0)
        XCTAssertGreaterThanOrEqual(desk.hold.bill(daysTo: voyage.day, care: desk.plan.care), 0)
        XCTAssertLessThanOrEqual(order.net(arriving: voyage.day), order.contract.reward(arriving: voyage.day))
        XCTAssertTrue(order.warning(on: voyage.day) != nil || order.contract.due > voyage.day)
        desk.plan.flagReturn(order.id)
        desk.plan.expressID = order.id
        voyage.shore = ShoreStation()
        voyage.shore?.approach.berth = .launch
        XCTAssertGreaterThan(desk.report(voyage).count(.wait), 0)
        desk.plan.flagReturn(order.id)
        let baseline = desk.project(voyage, plan: desk.plan)
        let options = FreightScenario.compare(desk, voyage: voyage)
        XCTAssertEqual(options.count, 6)
        XCTAssertTrue(options.allSatisfy { !$0.costChange(from: baseline).isEmpty })
        XCTAssertEqual(baseline.rows.last?.occupancy, 0)
        XCTAssertGreaterThan(baseline.deliveries(.relay), 0)
        for lane in FreightExchange(voyage).lanes(from: voyage.day) {
            XCTAssertTrue((0...100).contains(lane.coldShare()))
            XCTAssertGreaterThanOrEqual(lane.potential(standing: 100), lane.potential(standing: 0))
            XCTAssertNotNil(lane.fastest())
        }
        let early = FreightMove.sendBack(order, day: 1, duration: 10)
        XCTAssertGreaterThan(early.expense, 0)
        XCTAssertLessThan(early.reliability(), 0)
    }

    func testRejectCorruptBalancesDuplicateBidsAndUnavailableContracts() throws {
        let voyage = passage()
        var shop = MarketStation.initial(voyage)
        shop.plan.displays[0].slots = Int.max
        XCTAssertThrowsError(try shop.validate(for: voyage))
        var desk = FreightStation.initial(voyage)
        desk.plan.mode(.custom)
        let fake = FreightPick(code: Int.max, bay: .aft)
        desk.plan.picks = [fake]
        XCTAssertThrowsError(try desk.validate(for: voyage))
        desk.plan.picks = [fake, fake]
        XCTAssertThrowsError(try desk.validate(for: voyage))
        desk.plan.picks = []
        desk.plan.expressID = -1
        XCTAssertThrowsError(try desk.validate(for: voyage))
    }
}

extension TradeTests {
    func testSeaDayBidsPersistUntilPickupThenExpire() throws {
        var voyage = passage(.riviera, days: 9)
        voyage.day = 2
        var freight = FreightStation.initial(voyage)
        let tender = try XCTUnwrap(freight.firstPickup(voyage))
        XCTAssertEqual(tender.terminal.shift.day, 3)
        let plan = tender.solve(.service)
        XCTAssertFalse(plan.picks.isEmpty)
        freight.plan.commit(plan)
        try freight.validate(for: voyage)
        XCTAssertEqual(freight.report(voyage).moves.count, 0)
        freight.close(voyage)
        voyage.openNextWatch()
        XCTAssertTrue(plan.match(freight.plan))
        try freight.validate(for: voyage)
        let ticket = freight.report(voyage)
        XCTAssertEqual(ticket.count(.boarded), plan.picks.count)
        XCTAssertTrue(ticket.moves.contains { $0.contract.kind == .mail })
        freight.close(voyage)
        voyage.openNextWatch()
        XCTAssertTrue(freight.plan.picks.isEmpty)
        XCTAssertEqual(freight.hold.used(), plan.volume)
        try freight.validate(for: voyage)
    }

    func testEarlyReturnAtNextPierChargesOnceAndRemovesPriority() throws {
        var voyage = passage(.adriatic, days: 10)
        var freight = FreightStation.initial(voyage)
        let tender = try XCTUnwrap(freight.firstPickup(voyage))
        let cargo = try XCTUnwrap(tender.offers.first { offer in
            offer.due > 2 && tender.recommendedBay(offer) != nil
        })
        freight.plan.book(cargo, bay: try XCTUnwrap(tender.recommendedBay(cargo)))
        freight.close(voyage)
        voyage.openNextWatch()
        freight.plan.flagReturn(cargo.id)
        freight.plan.expressID = cargo.id
        let forecast = freight.report(voyage)
        let handedBack = try XCTUnwrap(forecast.moves.first)
        XCTAssertEqual(handedBack.action, .returned)
        XCTAssertEqual(handedBack.expense, cargo.earlyReturn(on: voyage.day))
        XCTAssertEqual(handedBack.income, 0)
        freight.close(voyage)
        voyage.openNextWatch()
        XCTAssertEqual(freight.standing, forecast.standing)
        XCTAssertEqual(freight.standing, 55)
        XCTAssertEqual(freight.hold.used(), 0)
        XCTAssertTrue(freight.plan.release.isEmpty)
        XCTAssertNil(freight.plan.expressID)
        XCTAssertEqual(freight.report(voyage).count(.returned), 0)
        try freight.validate(for: voyage)
    }

    func testWholePackContractLimitsAndUnstaffedCounterCapacity() throws {
        var voyage = passage()
        voyage.allocations[.crew] = WakeAllocation(crew: 0, budget: 0)
        var shop = MarketStation.initial(voyage)
        shop.plan.clerks = 3
        shop.plan.wrap = true
        shop.plan.shift = .morning
        shop.plan.supplier = .volume
        shop.plan.leadWith(.tote)
        shop.plan.applyTargets([.tote: 30, .postcard: 30, .fleece: 30])
        let audience = MarketAudience(voyage, traffic: .busy)
        XCTAssertEqual(audience.lineCapacity(shop.plan, gifts: true), 11)
        shop.plan.budget = 0
        let blocked = shop.simulate(audience).tally.invoice
        XCTAssertEqual(blocked.volume(), 0)
        XCTAssertGreaterThan(blocked.shortage(), 0)
        XCTAssertEqual(blocked.charge, 0)
        shop.plan.budget = 260
        let full = shop.simulate(audience).tally.invoice
        XCTAssertTrue(full.lots.allSatisfy { $0.units.isMultiple(of: 6) })
        XCTAssertGreaterThan(full.goods, 0)
        XCTAssertLessThanOrEqual(full.charge, 260)
        XCTAssertEqual(full.charge, full.goods + RetailSupplier.volume.fee)
        XCTAssertLessThanOrEqual(full.space() + shop.stores.usage(), MarketStores.capacity)
        try full.check(stores: shop.stores)
    }

    func testArchiveRejectsFalsifiedCashVouchersAndLiftingTimes() throws {
        var voyage = passage()
        var shop = MarketStation.initial(voyage)
        var freight = FreightStation.initial(voyage)
        shop.close(voyage)
        freight.close(voyage)
        voyage.openNextWatch()
        var retail = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(shop)) as? [String: Any])
        for (field, key) in [("stores", "cash"), ("club", "vouchers")] {
            let original = try XCTUnwrap(retail[field] as? [String: Any])
            var changed = original
            changed[key] = 9_999
            retail[field] = changed
            let damaged = try JSONDecoder().decode(MarketStation.self, from: JSONSerialization.data(withJSONObject: retail))
            XCTAssertThrowsError(try damaged.validate(for: voyage))
            retail[field] = original
        }
        var cargo = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(freight)) as? [String: Any])
        var entries = try XCTUnwrap(cargo["log"] as? [[String: Any]])
        var moves = try XCTUnwrap(entries[0]["moves"] as? [[String: Any]])
        XCTAssertFalse(moves.isEmpty)
        moves[0]["minutes"] = 100_000
        entries[0]["moves"] = moves
        cargo["log"] = entries
        let falsified = try JSONDecoder().decode(FreightStation.self, from: JSONSerialization.data(withJSONObject: cargo))
        XCTAssertThrowsError(try falsified.validate(for: voyage))
    }
}
