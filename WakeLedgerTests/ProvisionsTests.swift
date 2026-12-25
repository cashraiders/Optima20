import XCTest
@testable import cruiseshipmanager

@MainActor
final class ProvisionsTests: XCTestCase {
    private func passage(_ day: Int = 1, duration: Int = 7) -> WakeVoyage {
        var voyage = WakeVoyage.embark(name: "Galley audit", route: .adriatic, days: duration, seed: 319)
        voyage.day = day
        return voyage
    }

    func testCohortPortCalendarAndDeliveredBreakfastsAgreeWithHotel() async {
        for route in [WakeRoute.adriatic, .nordic, .riviera, .aegean] {
            for seed in [UInt64(0), 319, UInt64.max] {
                var voyage = WakeVoyage.embark(name: "Rooming list", route: route, days: 7, seed: seed)
                voyage.day = 2
                let aboard = HotelManifest().totalGuests(voyage)
                XCTAssertEqual(GalleyManifest.passengers(voyage), aboard)
                let share = voyage.isPortCall(day: 2) ? 61 : 75
                let lunch = GalleyManifest.turnout(for: .lunch, voyage: voyage, appetite: .expected)
                XCTAssertEqual(lunch, (aboard * share + 50) / 100)
                XCTAssertLessThanOrEqual(GalleyManifest.turnout(for: .supper, voyage: voyage, appetite: .busy), aboard)
                let breakfast = GalleyManifest.turnout(for: .breakfast, voyage: voyage, appetite: .expected)
                var hotel = HotelStation.initial(voyage)
                for party in HotelParty.allCases {
                    var order = hotel.breakfast.order(for: party)
                    order.quantity = hotel.breakfast.interested(party, voyage: voyage, manifest: hotel.manifest)
                    XCTAssertTrue(hotel.breakfast.write(order, voyage: voyage, manifest: hotel.manifest))
                }
                let trays = hotel.breakfast.dispatch(voyage, manifest: hotel.manifest).total
                XCTAssertGreaterThan(trays, 0)
                voyage.hotel = hotel
                XCTAssertEqual(GalleyManifest.turnout(for: .breakfast, voyage: voyage, appetite: .expected), breakfast - trays)
                XCTAssertEqual(GalleyManifest.turnout(for: .lunch, voyage: voyage, appetite: .expected), lunch)
                voyage.allocations[.dining] = .init(crew: 0, budget: 0)
                XCTAssertEqual(GalleyManifest.turnout(for: .breakfast, voyage: voyage, appetite: .expected), breakfast)
            }
        }
    }

    func testPantryIssuesOldestFirstAndNeverDoubleSpendsAUnit() async {
        var pantry = GalleyPantry()
        XCTAssertEqual(pantry.receive(.greens, units: 5, on: 1), 5)
        XCTAssertEqual(pantry.receive(.greens, units: 8, on: 2), 8)
        XCTAssertEqual(pantry.receive(.rice, units: 8, on: 2), 8)
        let first = pantry.nextToOpen(.greens, day: 2)
        XCTAssertEqual(first.count, 2)
        XCTAssertEqual(pantry.issue(.broth, pans: 6, day: 2), 6)
        XCTAssertFalse(pantry.lots.contains { $0.id == first[0] })
        XCTAssertEqual(pantry.inventory(on: 2)[.greens], 7)
        XCTAssertEqual(pantry.issue(.broth, pans: 20, day: 2), 2)
        XCTAssertEqual(pantry.issue(.broth, pans: 1, day: 2), 0)
        XCTAssertEqual(pantry.inventory(on: 2)[.greens], 5)
        XCTAssertTrue(pantry.validateLots(at: 2))
    }

    func testPartialFreezingThawingCapacityAndExpiry() async throws {
        var pantry = GalleyPantry()
        XCTAssertEqual(pantry.receive(.fish, units: 40, on: 1), 40)
        let id = try XCTUnwrap(pantry.lots.first?.id)
        XCTAssertTrue(pantry.relocate(id, units: 10, to: .frozen, day: 1))
        XCTAssertEqual(pantry.inventory(on: 1)[.fish], 30)
        let frozen = try XCTUnwrap(pantry.inZone(.frozen).first)
        XCTAssertEqual(frozen.units, 10)
        XCTAssertFalse(pantry.relocate(frozen.id, units: 11, to: .cold, day: 2))
        XCTAssertEqual(pantry.expire(after: 2), 30)
        XCTAssertTrue(pantry.relocate(frozen.id, units: 10, to: .cold, day: 3))
        XCTAssertEqual(pantry.moveLimit(for: frozen.id, to: .frozen, day: 3), 0)
        XCTAssertEqual(pantry.expire(after: 4), 10)
        XCTAssertEqual(pantry.receive(.greens, units: 200, on: 5), GalleyZone.cold.capacity)
        XCTAssertEqual(pantry.receive(.eggs, units: 5, on: 5), 0)
    }

    func testFreightCapsLeadTimesAndFullLockerWaste() async {
        var orders = GalleyOrderBook()
        XCTAssertFalse(orders.book(food: .oats, cases: 1, carrier: .reefer, day: 1, end: 5))
        XCTAssertFalse(orders.book(food: .fish, cases: 1, carrier: .market, day: 5, end: 5))
        XCTAssertTrue(orders.book(food: .fish, cases: 4, carrier: .tender, day: 1, end: 5))
        XCTAssertTrue(orders.book(food: .fish, cases: 4, carrier: .tender, day: 1, end: 5))
        XCTAssertFalse(orders.book(food: .rice, cases: 1, carrier: .tender, day: 1, end: 5))
        XCTAssertEqual(orders.committed(on: 1),136)
        XCTAssertFalse(orders.cancel(orders.orders[0].id, orderedToday: 2))
        var pantry = GalleyPantry()
        _ = pantry.receive(.greens, units: 100, on: 1)
        let landing = orders.unload(on: 1, into: &pantry)
        XCTAssertEqual(landing.received,20)
        XCTAssertEqual(landing.rejected,28)
        XCTAssertEqual(landing.cost,136)
        XCTAssertTrue(orders.orders.isEmpty)
        XCTAssertEqual(orders.unload(on: 1, into: &pantry).cost, 0)
    }

    func testRoomTurnsAndDietSplitsConserveGuests() async {
        var room = GalleyHall()
        room.tables = 6; room.layout = .pairs; room.sittings = 1
        let single = room.schedule(covers: 90, meal: .lunch, roomCrew: 1)
        XCTAssertLessThan(room.seated(in: single),90)
        for pattern in GalleyArrivals.allCases {
            room.arrivals = pattern
            room.sittings = 3
            let waves = room.schedule(covers: 91, meal: .supper, roomCrew: 4)
            XCTAssertEqual(waves.reduce(0) { $0 + $1.arrivals },91)
            XCTAssertTrue(waves.allSatisfy { $0.longest <= 30 && $0.served <= $0.arrivals })
        }
        let recommended = room.recommendTables(covers: 91, meal: .supper, roomCrew: 4)
        XCTAssertTrue((6...18).contains(recommended))
        var card = GalleyMenuCard.standard(.supper)
        card.chooseMain(.roast)
        XCTAssertEqual(card.alternative,.pilaf)
        XCTAssertEqual(card.platedSplit(for: 91).reduce(0) { $0 + $1.1 },91)
        XCTAssertEqual(card.dietCovers(.plant, covers: 91),23)
        card.chooseAlternative(.porridge)
        XCTAssertEqual(card.alternative,.pilaf)
    }

    func testProductionUsesFiniteTimeAndOrderAffectsResults() async {
        var pantry = GalleyPantry()
        _ = pantry.receive(.eggs, units: 40, on: 1)
        _ = pantry.receive(.greens, units: 40, on: 1)
        _ = pantry.receive(.oats, units: 40, on: 1)
        var card = GalleyMenuCard.standard(.breakfast)
        card.main = .eggs; card.alternative = .oatcakes; card.alternativePercent = 50
        var plan = GalleyCookPlan()
        plan.lead = 30; plan.roomHands = 0
        var firstStock = pantry, secondStock = pantry
        var first = GalleyKitchen(plan: plan, crew: 4)
        first.execute(card: card, covers: 80, day: 1, pantry: &firstStock)
        plan.priority = .alternate
        var second = GalleyKitchen(plan: plan, crew: 4)
        second.execute(card: card, covers: 80, day: 1, pantry: &secondStock)
        XCTAssertEqual(first.portionsCooked(for: .eggs),24)
        XCTAssertEqual(second.portionsCooked(for: .eggs),0)
        XCTAssertNotEqual(firstStock,secondStock)
        XCTAssertEqual(first.busiestRig(),.oven)
        plan.roomHands = 4
        var idle = GalleyKitchen(plan: plan, crew: 4)
        idle.execute(card: card, covers: 80, day: 1, pantry: &pantry)
        XCTAssertEqual(idle.runs.reduce(0) { $0 + $1.prepared },0)
    }

    func testForwardProjectionCannotMutateActualArchiveAndReceiptsReconcile() async throws {
        var voyage = passage(3, duration: 7)
        var station = GalleyStation.initial(voyage)
        let original = station
        let outlook = GalleyOutlook.project(station, voyage: voyage, days: 3, appetite: .expected)
        XCTAssertEqual(outlook.watches.count,3)
        XCTAssertEqual(station,original)
        for expected in outlook.watches {
            XCTAssertEqual(station.outcome(for: voyage),expected.receipt.watchImpact())
            station.close(voyage)
            let once = station
            station.close(voyage)
            XCTAssertEqual(station,once)
            XCTAssertEqual(station.receipts.last, expected.receipt)
            voyage.day += 1
            try station.validate(for: voyage)
            XCTAssertEqual(try JSONDecoder().decode(GalleyStation.self, from: JSONEncoder().encode(station)),station)
        }
    }

    func testStrategyTrialsArePreviewOnlyAndRejectStaleAcceptance() async {
        let voyage = passage()
        var station = GalleyStation.initial(voyage)
        station.menus[.breakfast]?.chooseMain(.eggs)
        station.menus[.lunch]?.chooseMain(.frittata)
        let initial = station
        for aim in GalleyMenuAim.allCases {
            let comparison = station.rehearseMenus(aim: aim, voyage: voyage)
            XCTAssertEqual(station,initial)
            XCTAssertGreaterThanOrEqual(comparison.after.served * 10, comparison.before.served * 9)
            var other = station
            other.menus[.supper]?.reverseServiceMix()
            XCTAssertFalse(other.adoptMenuTrial(comparison))
            if !comparison.changes().isEmpty {
                XCTAssertTrue(station.adoptMenuTrial(comparison))
                XCTAssertEqual(station.preview(voyage).receipt.served,comparison.after.served)
                station = initial
            }
        }
    }

    func testFourteenDayStressPassageValidatesAfterEveryWatch() async throws {
        for seed in 0..<4 {
            var voyage = WakeVoyage.embark(name: "Inventory stress", route: .adriatic, days: 14, seed: UInt64(seed))
            var station = GalleyStation.initial(voyage)
            station.cooking.lead = 90; station.cooking.roomHands = seed
            station.hall.tables = 6; station.hall.layout = .pairs
            for day in 1...14 {
                try station.validate(for: voyage)
                XCTAssertEqual(voyage.day,day)
                let outlook = GalleyOutlook.project(station, voyage: voyage, days: 4, appetite: .busy)
                if let order = GalleyRestockSuggestion.firstFeasible(outlook: outlook, book: station.orders, day: day, end: 14) {
                    XCTAssertTrue(station.confirmSuggestion(order, voyage: voyage))
                }
                let quote = station.outcome(for: voyage)
                XCTAssertTrue((0...180).contains(quote.cost))
                XCTAssertTrue((-4...2).contains(quote.mood))
                XCTAssertLessThanOrEqual(quote.summary.count,140)
                station.close(voyage)
                if day == 14 { voyage.isComplete = true } else { voyage.day += 1 }
            }
            try station.validate(for: voyage)
            XCTAssertEqual(station.receipts.count,14)
            XCTAssertEqual(station.outcome(for: voyage).cost,0)
        }
    }

    func testForecastReservesReceivingSpaceAndHonorsCaseSize() async throws {
        let voyage = passage(7)
        var station = GalleyStation.initial(voyage)
        station.pantry = GalleyPantry()
        _ = station.pantry.receive(.oats, units: 145, on: 7)
        _ = station.pantry.receive(.eggs, units: 120, on: 7)
        let full = GalleyOutlook.project(station, voyage: voyage, days: 1, appetite: .expected)
        XCTAssertFalse(full.shortages().isEmpty)
        XCTAssertEqual(full.receivingRoom(for: .greens, day: 7), 0)
        XCTAssertNil(GalleyRestockSuggestion.firstFeasible(outlook: full, book: station.orders, day: 7, end: 7))
        let eggLot = try XCTUnwrap(station.pantry.inZone(.cold).first)
        station.writeOff(eggLot.id, units: 8)
        let next = GalleyOutlook.project(station, voyage: voyage, days: 1, appetite: .expected)
        let suggestion = try XCTUnwrap(GalleyRestockSuggestion.firstFeasible(outlook: next, book: station.orders, day: 7, end: 7))
        XCTAssertEqual(suggestion.cases, 1)
        XCTAssertTrue(station.confirmSuggestion(suggestion, voyage: voyage))
        let reserved = GalleyOutlook.project(station, voyage: voyage, days: 1, appetite: .expected)
        XCTAssertEqual(reserved.receivingRoom(for: .greens, day: 7), 2)
    }

    func testMalformedAndInconsistentStateIsRejectedBeforeForecast() async throws {
        let voyage = passage()
        let healthy = GalleyStation.initial(voyage)
        let encoded = try JSONEncoder().encode(healthy)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String:Any])
        var emptyCompleted = object
        var finished = passage()
        finished.day = finished.days
        finished.isComplete = true
        emptyCompleted["closedThrough"] = finished.days
        let missingReceipts = try JSONDecoder().decode(GalleyStation.self, from: JSONSerialization.data(withJSONObject: emptyCompleted))
        XCTAssertThrowsError(try missingReceipts.validate(for: finished))
        for corrupt in ["closedThrough", "discardedToday"] {
            var damaged = object
            damaged[corrupt] = Int.max
            let state = try JSONDecoder().decode(GalleyStation.self, from: JSONSerialization.data(withJSONObject: damaged))
            XCTAssertThrowsError(try state.validate(for: voyage))
        }
        var pantry = try XCTUnwrap(object["pantry"] as? [String:Any])
        var lots = try XCTUnwrap(pantry["lots"] as? [[String:Any]])
        lots[0]["received"] = Int.max; lots[0]["units"] = Int.max
        pantry["lots"] = lots; object["pantry"] = pantry
        let invalid = try JSONDecoder().decode(GalleyStation.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertThrowsError(try invalid.validate(for: voyage))
    }

    func testMarketResupplyReconcilesMenuStockAndOvenRecommendation() async throws {
        var voyage = passage()
        voyage.allocations[.dining] = .init(crew: 6, budget: 800)
        var station = GalleyStation.initial(voyage)
        station.pantry = GalleyPantry()
        var menu = station.card(.breakfast)
        menu.chooseMain(.oatcakes)
        menu.alternativePercent = 0
        station.menus[.breakfast] = menu
        station.cooking.lead = 30
        station.hall.tables = 18
        XCTAssertTrue(station.orders.book(food: .oats, cases: 4, carrier: .market, day: 1, end: voyage.days))
        XCTAssertEqual(station.orders.inbound(.oats, through: 1), 0)
        XCTAssertEqual(station.orders.inbound(.oats, through: 2), 24)
        station.close(voyage)
        voyage.day = 2

        let covers = GalleyManifest.turnout(for: .breakfast, voyage: voyage, appetite: .expected)
        let pans = (covers + 7) / 8
        let required = pans * 2  // Eight covers per pan, two oat units per recipe.
        XCTAssertEqual(menu.shoppingList(for: covers), [.oats: required])
        XCTAssertEqual(station.requirementSheet(voyage)[.oats], required)
        XCTAssertEqual(station.availableBeforeService(voyage).inventory(on: 2)[.oats], 24)
        XCTAssertEqual(station.coverRequirement(.oats, voyage: voyage), max(0, required - 24))
        XCTAssertEqual(station.allocateRange(for: .breakfast, voyage: voyage), [.oven: pans * 10])
        XCTAssertEqual(station.cooking.startup(at: .breakfast), 420)
        let single = try XCTUnwrap(station.preview(voyage).tickets.first?.kitchen.runs.first)
        XCTAssertEqual(single.bottleneck(), GalleyRig.oven.rawValue + " capacity")
        XCTAssertEqual(station.recommendedExtraLine(voyage: voyage), .oven)

        station.cooking.extraLine = .oven
        let second = try XCTUnwrap(station.preview(voyage).tickets.first?.kitchen.runs.first)
        XCTAssertGreaterThan(second.prepared, single.prepared)
        station.close(voyage)
        XCTAssertEqual(station.receipts.last?.landed, 24)
        XCTAssertEqual(station.orders.inbound(.oats, through: 2), 0)
        XCTAssertEqual(station.pantry.inventory(on: 2)[.oats], 24 - second.prepared * 2)
    }
}
