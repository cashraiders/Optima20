import XCTest
@testable import cruiseshipmanager

final class EngineeringTests: XCTestCase {
    private func voyage(route: WakeRoute = .riviera, days: Int = 7, day: Int = 1, seed: UInt64 = 414) -> WakeVoyage {
        var result = WakeVoyage.embark(name: "Plant worksheet", route: route, days: days, seed: seed)
        result.day = day
        return result
    }

    func testEveryRouteAndClosingWatchReconcile() throws {
        for route in WakeRoute.allCases {
            for strategy in PlantStrategy.allCases {
                var trip = voyage(route: route, days: 14)
                var station = strategy.stage(on: PlantStation.initial(trip), voyage: trip)
                let forecast = PlantPassageProjection.run(station, voyage: trip, strategy: .posted, contingency: .routine)
                for day in 1...14 {
                    trip.day = day
                    try station.validate(for: trip)
                    let opening = station
                    let b = station.evaluate(trip)
                    let quote = station.outcome(for: trip)
                    XCTAssertEqual(quote, b.quote())
                    XCTAssertTrue((0...180).contains(quote.cost))
                    XCTAssertTrue((-4...2).contains(quote.mood))
                    XCTAssertLessThanOrEqual(quote.summary.count, 140)
                    XCTAssertEqual(b.fuel.closingFuel, opening.fuel.litres + b.fuel.loaded - b.fuel.burned)
                    XCTAssertEqual(b.water.closingFresh, opening.water.fresh + b.water.landed + b.water.made - b.water.consumed - b.water.discarded)
                    for circuit in PlantCircuit.allCases {
                        XCTAssertLessThanOrEqual(b.grid.served[circuit] ?? 0, b.grid.demand[circuit] ?? 0)
                    }
                    station.close(trip)
                    XCTAssertEqual(station.log.last, forecast.rows[day - 1])
                    XCTAssertEqual(station.grid.batteryKWh, b.grid.batteryEnd)
                    let settled = station
                    station.close(trip)
                    XCTAssertEqual(station, settled, "Repeated close must not issue parts or debit tanks again")
                    let data = try JSONEncoder().encode(station)
                    station = try JSONDecoder().decode(PlantStation.self, from: data)
                }
                trip.isComplete = true
                try station.validate(for: trip)
                XCTAssertEqual(station.log.count, 14)
            }
        }
    }

    func testMidPassageStartUsesOnlyRemainingDays() throws {
        var trip = voyage(days: 8, day: 5)
        var station = PlantStation.initial(trip)
        try station.validate(for: trip)
        station.close(trip)
        trip.day = 6
        try station.validate(for: trip)
        XCTAssertEqual(station.log.map(\.day), [5])
        XCTAssertEqual(PlantPassageProjection.run(station, voyage: trip, strategy: .posted, contingency: .routine).rows.map(\.day), [6, 7, 8])
    }

    func testCalendarWeatherAndPassageAgreeWithShoreAcrossRoutes() {
        for route in WakeRoute.allCases {
            for duration in 3...14 {
                var trip = voyage(route: route, days: duration)
                for day in 1...duration {
                    trip.day = day
                    let context = PlantConditions(trip)
                    XCTAssertEqual(context.portCall, trip.isPortCall(day: day))
                    XCTAssertEqual(context.guests, HotelManifest().totalGuests(trip) * 10)
                    XCTAssertEqual(context.alongside, context.portCall)
                    XCTAssertEqual(context.air, Double(HarborAir.sample(trip, day: day).warmth))
                    if context.portCall {
                        XCTAssertEqual(context.miles, PortAlmanac.scheduledMiles(trip, day: day))
                    } else {
                        XCTAssertGreaterThanOrEqual(context.miles, 270)
                    }
                    let expected = (1...duration).first { $0 > day && trip.isPortCall(day: $0) }
                    XCTAssertEqual(PlantConditions.nextPier(after: day, voyage: trip), expected)
                }
            }
        }
    }

    func testTenderHoldsSuppliesUntilPierAndKeepsHotelPortDemand() {
        var trip = voyage(route: .nordic)
        var shore = ShoreStation.initial(trip)
        shore.approach.berth = .launch
        trip.shore = shore
        var station = PlantStation.initial(trip)
        station.fuel.cleanAtPort = true
        XCTAssertTrue(station.workshop.request(.filter, quantity: 2))
        let anchored = station.evaluate(trip)
        XCTAssertTrue(anchored.context.portCall)
        XCTAssertFalse(anchored.context.alongside)
        XCTAssertEqual(anchored.grid.shoreKW, 0)
        XCTAssertEqual(anchored.fuel.loaded, 0)
        XCTAssertEqual(anchored.water.landed, 0)
        XCTAssertEqual(anchored.environment.offloaded, 0)
        XCTAssertEqual(anchored.costs[.supplies], 0)
        XCTAssertNil(PlantConditions.nextPier(after: trip.day, voyage: trip))
        station.planBunker(trip)
        let fuelOrder = station.fuel.bunkerOrder
        station.close(trip)
        XCTAssertEqual(station.fuel.bunkerOrder, fuelOrder)
        XCTAssertGreaterThan(station.water.landingOrder, 0)
        XCTAssertTrue(station.fuel.cleanAtPort)
        XCTAssertEqual(station.workshop.requisition[.filter], 2)
        trip.day = 2
        let tenderContext = PlantConditions(trip)
        trip.shore?.approach.berth = .quay
        let alongside = station.evaluate(trip)
        XCTAssertTrue(alongside.context.alongside)
        XCTAssertEqual(alongside.context.hotelDemand(.galley), tenderContext.hotelDemand(.galley))
        XCTAssertEqual(alongside.fuel.loaded, fuelOrder)
        XCTAssertGreaterThan(alongside.water.landed, 0)
        XCTAssertGreaterThan(alongside.grid.shoreKW, 0)
        XCTAssertGreaterThan(alongside.costs[.supplies] ?? 0, 0)
        station.close(trip)
        XCTAssertEqual(station.water.landingOrder, 0)
        XCTAssertFalse(station.fuel.cleanAtPort)
        XCTAssertTrue(station.workshop.requisition.isEmpty)
    }

    func testGridServesPriorityAndRespectsProtectedCharge() {
        let trip = voyage(day: 2), context = PlantConditions(trip)
        var station = PlantStation.initial(trip)
        station.grid.modes = Dictionary(uniqueKeysWithValues: PlantGrid.sets.map { ($0, .idle) })
        station.grid.batteryKWh = 3_600
        station.grid.bankReserve = 50
        station.grid.batteryMode = .buffer
        station.grid.priority = .water
        let demand: [PlantCircuit: Int] = [.essential: 40, .water: 80, .galley: 80, .climate: 80, .amenities: 30]
        let balance = station.grid.dispatch(load: demand, conditions: context, workshop: station.workshop, offline: [], fuelLitres: 0)
        XCTAssertEqual(balance.served[.essential], 40)
        XCTAssertGreaterThan(balance.served[.water] ?? 0, 0)
        XCTAssertEqual(balance.served[.galley], 0)
        XCTAssertGreaterThanOrEqual(balance.batteryEnd, 1_800)
        station.grid.batteryMode = .conserve
        XCTAssertEqual(station.grid.dischargeLimit(), 0)
        station.grid.batteryMode = .recharge
        XCTAssertEqual(station.grid.acceptanceLimit(), 0)
    }

    func testFuelRationingSeparatesHotelAndNavigation() {
        let trip = voyage(day: 2)
        var station = PlantStation.initial(trip)
        station.fuel.litres = 4_000
        station.fuel.reservePercent = 0
        station.fuel.priority = .hotel
        let hotel = station.evaluate(trip)
        station.fuel.priority = .passage
        let passage = station.evaluate(trip)
        XCTAssertGreaterThan(passage.fuel.miles, hotel.fuel.miles)
        XCTAssertLessThan(passage.gridUtilisation(), hotel.gridUtilisation())
        station.fuel.reservePercent = 20
        let protected = station.evaluate(trip)
        XCTAssertEqual(protected.fuel.burned, 0)
        XCTAssertEqual(protected.fuel.closingFuel, 4_000)
        XCTAssertEqual(protected.fuel.remainingRange(), 0)
    }

    func testWorkshopAllocatesPartsOnceAndHonoursDueDates() throws {
        var trip = voyage()
        var shop = PlantWorkshop.commissioned(seed: 414)
        shop.health[.portSet] = 45
        XCTAssertTrue(shop.schedule(.portSet, scope: .overhaul, due: 1, priority: 3, voyage: trip))
        XCTAssertFalse(shop.schedule(.portSet, scope: .inspect, due: 1, priority: 2, voyage: trip))
        XCTAssertTrue(shop.schedule(.chiller, scope: .inspect, due: 3, priority: 1, voyage: trip))
        let first = shop.planShift(PlantConditions(trip))
        XCTAssertTrue(first.offline.contains(.portSet))
        XCTAssertFalse(first.offline.contains(.chiller))
        shop.finishShift(first)
        let partly = try XCTUnwrap(shop.queueOrder(machine: .portSet))
        XCTAssertTrue(partly.started)
        XCTAssertFalse(shop.cancel(.portSet))
        XCTAssertFalse(shop.revise(.portSet, due: 0, priority: 3, voyage: trip))
        let issued = shop.stock
        trip.day += 1
        let second = shop.planShift(PlantConditions(trip))
        shop.finishShift(second)
        XCTAssertEqual(issued, shop.stock)
        XCTAssertNil(shop.queueOrder(machine: .portSet))
        XCTAssertEqual(shop.condition(.portSet), 100)
        XCTAssertTrue(shop.cancel(.chiller))
    }

    func testStoresDeliveryFollowsWorkNotPrecedesIt() throws {
        let trip = voyage()
        var shop = PlantWorkshop.commissioned(seed: 25)
        shop.stock[.filter] = 0
        XCTAssertTrue(shop.schedule(.freshMaker, scope: .inspect, due: 1, priority: 3, voyage: trip))
        shop.provisionQueue()
        XCTAssertEqual(shop.requisition[.filter], 1)
        XCTAssertFalse(shop.request(.filter, quantity: Int.max))
        let context = PlantConditions(trip)
        let shift = shop.planShift(context)
        XCTAssertEqual(shift.held[.freshMaker], "Waiting for parts")
        XCTAssertEqual(shop.purchaseCost(at: context), PlantPart.filter.rate)
        shop.finishShift(shift)
        shop.receiveParts(at: context)
        XCTAssertEqual(shop.stock[.filter], 1)
        XCTAssertTrue(shop.requisition.isEmpty)
        XCTAssertEqual(shop.planShift(context).hours[.freshMaker], 4)
    }

    func testFreshWaterRecyclingFlushAndWeatherResponse() {
        let trip = voyage(day: 2), climate = PlantConditions(trip)
        var station = PlantStation.initial(trip)
        station.water.recovered = 35
        station.water.flush = true
        station.water.membraneScale = 45
        let flushed = station.evaluate(trip)
        XCTAssertEqual(flushed.water.made, 0)
        XCTAssertTrue(flushed.water.flushCompleted)
        XCTAssertGreaterThan(flushed.water.recycled, 0)
        station.water.record(flushed.water, conditions: climate)
        XCTAssertEqual(station.water.membraneScale, 20)
        XCTAssertFalse(station.water.flush)
        station.water.reuseLaundry = false
        XCTAssertEqual(station.evaluate(trip).water.recycled, 0)
        station.water.fresh = 0
        station.planFreshWater(trip)
        XCTAssertEqual(station.water.production % 20, 0)
        XCTAssertGreaterThan(station.water.production, 0)
        station.climate.thermalSetback(climate)
        XCTAssertEqual(station.climate.ventilation, .gentle)
        station.climate.setAll(99)
        XCTAssertTrue(station.climate.setpoints.values.allSatisfy { $0 == 26 })
    }

    func testZonePrioritiesAndEffluentContingency() {
        let trip = voyage(route: .aegean, day: 2), context = PlantConditions(trip)
        var station = PlantStation.initial(trip)
        station.climate.priority = .mess
        let report = station.climate.distribute(context, servedKW: 10, efficiency: 1)
        XCTAssertGreaterThan(report.served[.mess] ?? 0, 0)
        station.environment.holding = 460
        station.environment.sortingCrew = 0
        let b = station.evaluate(trip)
        let unfed = station.environment.assess(context, water: b.water, powerFraction: 0)
        XCTAssertGreaterThan(unfed.overflow, 0)
        XCTAssertEqual(unfed.closing, 460)
        XCTAssertGreaterThan(unfed.unsorted, 0)
        station.environment.sortingCrew = 3
        let sorted = station.environment.assess(context, water: b.water, powerFraction: 1)
        XCTAssertLessThan(sorted.unsorted, unfed.unsorted)
        XCTAssertLessThan(sorted.overflow, unfed.overflow)
    }

    func testReserveTrialsAreBoundedAndDoNotMutateDraft() {
        let trip = voyage(day: 2)
        let original = PlantStation.initial(trip)
        let trials = PlantReserveSurvey.run(original, voyage: trip)
        XCTAssertEqual(Set(trials.map(\.unit)), Set(PlantGrid.sets))
        XCTAssertEqual(trials.map { $0.lostPower() }, trials.map { $0.lostPower() }.sorted(by: >))
        for trial in trials {
            XCTAssertEqual(trial.outage.grid.units[trial.unit], 0)
            XCTAssertEqual(trial.replacement.grid.units[trial.unit], 0)
        }
        let missed = PlantPassageProjection.run(original, voyage: trip, strategy: .thrift, contingency: .relay)
        let posted = PlantPassageProjection.run(original, voyage: trip, strategy: .posted, contingency: .routine)
        XCTAssertNotEqual(missed.rows, posted.rows)
        XCTAssertEqual(original, PlantStation.initial(trip))
        XCTAssertEqual(missed.rows.count, trip.days - trip.day + 1)
    }

    func testCorruptArchiveIsRejectedBeforeDerivedArithmetic() {
        let trip = voyage()
        func rejected(_ mutate: (inout PlantStation) -> Void) {
            var station = PlantStation.initial(trip)
            mutate(&station)
            XCTAssertThrowsError(try station.validate(for: trip))
        }
        rejected { $0.fuel.litres = Int.max }
        rejected { $0.grid.modes[.drive] = .peak }
        rejected { $0.climate.temperatures[.mess] = Int.min }
        rejected { $0.workshop.requisition[.relay] = Int.max }
        rejected { $0.environment.holding = -1 }
        rejected { $0.water.production = 21 }
        rejected { $0.fuel.totalMiles = 20 }
        rejected { $0.workshop.jobs = [.init(machine: .aftSet, scope: .refit, due: 1, priority: 4, remaining: 12)] }
    }

    func testGeneratorStandbyRecoversAfterPierSparesAndCompletedRepair() throws {
        for (route, seed) in [(WakeRoute.riviera, UInt64(414)), (.aegean, 91)] {
            var trip = voyage(route: route, days: 9, day: 2, seed: seed)
            var station = PlantStation.initial(trip)
            station.fuel.litres = PlantFuel.capacity
            station.grid.modes = [.portSet: .peak, .centerSet: .idle, .aftSet: .idle]
            station.grid.batteryKWh = 0
            station.workshop.health[.centerSet] = 0
            station.workshop.stock[.relay] = 0
            XCTAssertTrue(station.workshop.schedule(.centerSet, scope: .refit, due: 2, priority: 3, voyage: trip))
            let job = try XCTUnwrap(station.workshop.queueOrder(machine: .centerSet))
            station.workshop.provisionQueue()

            let failed = PlantReserveSurvey.run(station, voyage: trip)
            let exposed = try XCTUnwrap(failed.first { $0.unit == .portSet })
            XCTAssertGreaterThan(exposed.lostPower(), 0)
            XCTAssertFalse(exposed.coreServiceHolds())
            XCTAssertEqual(PlantReserveSurvey.redundancyVerdict(failed), "One generator outage leaves core service exposed.")
            for day in 2...3 {
                trip.day = day
                XCTAssertEqual(station.workshop.missingParts(for: job), [.relay: 1])
                XCTAssertEqual(station.evaluate(trip).shift.status(job), "Waiting for parts")
                station.close(trip)
            }

            trip.day = 4
            XCTAssertTrue(station.workshop.missingParts(for: job).isEmpty)
            let repair = station.evaluate(trip)
            XCTAssertEqual(repair.shift.status(job), "Completes this watch")
            XCTAssertTrue(repair.shift.offline.contains(.centerSet))
            station.close(trip)

            trip.day = 5
            XCTAssertFalse(PlantConditions(trip).alongside)
            XCTAssertNil(station.workshop.queueOrder(machine: .centerSet))
            let repaired = PlantReserveSurvey.run(station, voyage: trip)
            let standby = try XCTUnwrap(repaired.first { $0.unit == .portSet })
            XCTAssertGreaterThan(standby.recoveredPower(), exposed.recoveredPower())
            XCTAssertGreaterThan(standby.replacement.grid.units[.centerSet] ?? 0, 0)
            XCTAssertTrue(standby.coreServiceHolds())
            XCTAssertEqual(PlantReserveSurvey.redundancyVerdict(repaired), "Core services hold in every recovery case.")
        }
    }
}
