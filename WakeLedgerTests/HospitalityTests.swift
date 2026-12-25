import XCTest
@testable import cruiseshipmanager

@MainActor
final class HospitalityTests: XCTestCase {
    func testRollUsesQuotedWorkAndPreservesLinenAcrossFourteenWatches() throws {
        for route in WakeRoute.allCases {
            var voyage = WakeVoyage.embark(name: "Hotel trial", route: route, days: 14, seed: 754)
            var hotel = HotelStation.initial(voyage)
            for day in 1...14 {
                voyage.day = day
                let strategy = HotelStrategy.allCases[day % HotelStrategy.allCases.count]
                strategy.apply(to: &hotel, voyage: voyage)
                try hotel.validate(for: voyage)
                let quote = hotel.outcome(for: voyage)
                let sheet = hotel.watchSheet(voyage)
                XCTAssertEqual(quote.cost, sheet.invoice)
                XCTAssertEqual(quote.mood, sheet.moodEffect())
                XCTAssertTrue((0...180).contains(quote.cost))
                XCTAssertTrue((-4...2).contains(quote.mood))
                XCTAssertLessThanOrEqual(quote.summary.count, 140)
                hotel.close(voyage)
                try hotel.validate(for: voyage)
                XCTAssertEqual(hotel.reviews.last, HotelGuestReview(day: day, sheet: sheet))
                XCTAssertEqual(hotel.laundry.shelf + hotel.laundry.damp + hotel.laundry.basket, HotelLaundry.inventory)
                XCTAssertTrue(hotel.programs.bookings.isEmpty)
                let closed = hotel
                hotel.close(voyage)
                XCTAssertEqual(hotel, closed)
                let encoded = try JSONEncoder().encode(hotel)
                hotel = try JSONDecoder().decode(HotelStation.self, from: encoded)
                XCTAssertEqual(hotel, closed)
            }
            XCTAssertEqual(hotel.reviews.count, 14)
        }
    }

    func testCabinMovesUseSpareRoomsAndCannotDoubleSpendAnUpgrade() {
        let voyage = WakeVoyage.embark(name: "Upgrades", route: .riviera, days: 7, seed: 4)
        var hotel = HotelStation.initial(voyage)
        let passengers = hotel.manifest.totalGuests(voyage)
        let original = hotel.manifest.assigned(.couples, to: .ocean, voyage: voyage)
        let queue = hotel.housekeeping.pending(.inside)
        XCTAssertTrue(hotel.upgrade(.couples, from: .inside, voyage: voyage))
        XCTAssertEqual(hotel.manifest.assigned(.couples, to: .ocean, voyage: voyage), original + 1)
        XCTAssertEqual(hotel.housekeeping.pending(.inside), queue + 1)
        XCTAssertTrue(hotel.upgrade(.couples, from: .ocean, voyage: voyage))
        XCTAssertFalse(hotel.upgrade(.families, from: .inside, voyage: voyage))
        XCTAssertFalse(hotel.upgrade(.couples, from: .balcony, voyage: voyage))
        XCTAssertEqual(hotel.manifest.totalGuests(voyage), passengers)
        XCTAssertEqual(hotel.housekeeping.upgradesToday, 2)
        XCTAssertNoThrow(try hotel.validate(for: voyage))
    }

    func testLinenTransfersRequireSeparateStagesAndStaffForTurnovers() {
        var voyage = WakeVoyage.embark(name: "Linen passage", route: .nordic, days: 7, seed: 91)
        var hotel = HotelStation.initial(voyage)
        hotel.laundry.cycle = .hot
        hotel.laundry.drying = .rack
        _ = hotel.laundry.setBatches(hotel.laundry.machineLimit(voyage), voyage: voyage)
        let before = hotel.laundry
        let sheet = hotel.watchSheet(voyage)
        XCTAssertEqual(sheet.linen.dried, min(4, before.damp))
        XCTAssertEqual(sheet.linen.kitsOnShelf, before.shelf + sheet.linen.dried)
        XCTAssertGreaterThan(sheet.linen.washed, 0)
        hotel.close(voyage)
        XCTAssertEqual(hotel.laundry.damp, before.damp + sheet.linen.washed - sheet.linen.dried)
        XCTAssertEqual(hotel.laundry.shelf, sheet.linen.kitsOnShelf - sheet.desk.kits - sheet.cabins.kitsUsed)
        voyage.day = 2
        voyage.allocations[.cabins] = .init(crew: 0, budget: 1_000)
        voyage.allocations[.dining] = .init(crew: 0, budget: 1_000)
        let noStaff = hotel.watchSheet(voyage)
        XCTAssertEqual(noStaff.cabins.roomsServiced, 0)
        XCTAssertTrue(noStaff.desk.sent.isEmpty)
    }

    func testOverlappingProgramsNeverDoubleBookAndPreviewRespectsQueue() {
        let voyage = WakeVoyage.embark(name: "Playbill", route: .adriatic, days: 7, seed: 2)
        var hotel = HotelStation.initial(voyage)
        let party = HotelParty.explorers
        let aboard = hotel.manifest.passengers(in: party, voyage: voyage)
        for venue in HotelVenue.allCases {
            hotel.programs.schedule(hotel.programs.card(venue).activity, in: .afternoon)
            XCTAssertTrue(hotel.programs.book(aboard, for: party, at: venue, manifest: hotel.manifest, voyage: voyage))
        }
        let audience = hotel.watchSheet(voyage).audience
        let used = audience.busyGuests(party, in: .afternoon, programs: hotel.programs)
        XCTAssertLessThanOrEqual(used, aboard)
        XCTAssertGreaterThan(hotel.programs.waiting(.salon, audience: audience), 0)
        let slots = HotelItinerary(station: hotel, voyage: voyage, party: party)
        let alternatives = slots.alternatives(for: .salon)
        let best = try? XCTUnwrap(slots.leastDisruptive(alternatives, current: .afternoon))
        XCTAssertNotNil(best)
        XCTAssertNotEqual(best?.slot, .afternoon)
        let blocked = hotel.programs.book(aboard + 1, for: party, at: .salon, manifest: hotel.manifest, voyage: voyage)
        XCTAssertFalse(blocked)
        hotel.programs.setOpen(false, for: .theater)
        XCTAssertEqual(hotel.watchSheet(voyage).audience.audience(.theater), 0)
        XCTAssertTrue(hotel.programs.book(0, for: party, at: .theater, manifest: hotel.manifest, voyage: voyage))
    }

    func testBalancedAdmissionPreservesSeatsForTheSecondPartyAndWalkIns() {
        let voyage = WakeVoyage.embark(name: "Shared sessions", route: .riviera, days: 5, seed: 12)
        var hotel = HotelStation.initial(voyage)
        let first = hotel.manifest.passengers(in: .families, voyage: voyage)
        let second = hotel.manifest.passengers(in: .couples, voyage: voyage)
        XCTAssertTrue(hotel.programs.book(first, for: .families, at: .pool, manifest: hotel.manifest, voyage: voyage))
        XCTAssertTrue(hotel.programs.book(second, for: .couples, at: .pool, manifest: hotel.manifest, voyage: voyage))
        let fifo = hotel.programs.confirmed(voyage, manifest: hotel.manifest)
        hotel.programs.setAdmission(.balanced, for: .pool)
        let shared = hotel.programs.confirmed(voyage, manifest: hotel.manifest)
        XCTAssertGreaterThan(shared.reservedSeats(.pool, party: .couples), fifo.reservedSeats(.pool, party: .couples))
        hotel.programs.setAdmission(.standby, for: .pool)
        let mixed = hotel.watchSheet(voyage).audience
        XCTAssertGreaterThan(mixed.arrivals(.pool), 0)
        XCTAssertLessThan(mixed.reservedSeats(.pool), mixed.audience(.pool))
    }

    func testBreakfastCompetesForRunnerTimeAndHeldTicketPersists() throws {
        var voyage = WakeVoyage.embark(name: "Runner round", route: .aegean, days: 7, seed: 81)
        var hotel = HotelStation.initial(voyage)
        let first = try XCTUnwrap(hotel.desk.tickets.first)
        XCTAssertTrue(hotel.desk.chooseRemedy(.wait, for: first.id, today: voyage.day))
        XCTAssertTrue(hotel.desk.markPriority(first.id))
        let baseline = hotel.watchSheet(voyage).desk.availableMinutes
        let order = hotel.breakfast.suggested(.explorers, voyage: voyage, manifest: hotel.manifest)
        XCTAssertTrue(hotel.breakfast.write(order, voyage: voyage, manifest: hotel.manifest))
        let plan = hotel.watchSheet(voyage)
        XCTAssertGreaterThan(plan.trays.total, 0)
        XCTAssertEqual(plan.desk.availableMinutes, baseline - plan.trays.usedMinutes)
        XCTAssertFalse(plan.desk.sent.contains(first.id))
        hotel.close(voyage)
        voyage.day += 1
        let carried = try XCTUnwrap(hotel.desk.ticket(first.id))
        XCTAssertTrue(carried.flagged)
        XCTAssertEqual(carried.daysWaiting(on: voyage.day), 1)
        XCTAssertTrue(hotel.desk.chooseRemedy(.credit, for: first.id, today: voyage.day))
        XCTAssertTrue(hotel.watchSheet(voyage).desk.sent.contains(first.id))
    }

    func testStartingMidVoyageForecastHonorsRemainingWatchesAndLeavesDraftUntouched() throws {
        var voyage = WakeVoyage.embark(name: "Late opening", route: .nordic, days: 7, seed: 844)
        voyage.day = 6
        let initial = HotelStation.initial(voyage)
        let rehearsal = HotelRehearsal.compare(.family, station: initial, voyage: voyage)
        let preview = rehearsal.nextWatches(voyage, count: 10)
        XCTAssertEqual(preview.map(\.day), [6, 7])
        XCTAssertTrue(initial.reviews.isEmpty)
        XCTAssertTrue(initial.programs.bookings.isEmpty)
        XCTAssertGreaterThan(rehearsal.candidate.programs.requested(.families, at: .pool), 0)
        var actual = rehearsal.candidate
        actual.close(voyage)
        voyage.day = 7
        actual.close(voyage)
        XCTAssertEqual(actual.reviews, preview)
        try actual.validate(for: voyage)
    }

    func testInvalidArchivesAreRejectedBeforeArithmeticOrDispatch() throws {
        let voyage = WakeVoyage.embark(name: "Import checks", route: .nordic, days: 6, seed: 55)
        let initial = HotelStation.initial(voyage)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(initial))
        let saved = try XCTUnwrap(json as? [String: Any])
        func rejected(_ change: (inout [String: Any]) throws -> Void) throws {
            var edited = saved
            try change(&edited)
            let data = try JSONSerialization.data(withJSONObject: edited)
            XCTAssertThrowsError(try JSONDecoder().decode(HotelStation.self, from: data).validate(for: voyage))
        }
        try rejected { archive in
            var laundry = try XCTUnwrap(archive["laundry"] as? [String: Any])
            laundry["shelf"] = Int.max
            archive["laundry"] = laundry
        }
        try rejected { archive in
            var desk = try XCTUnwrap(archive["desk"] as? [String: Any])
            var tickets = try XCTUnwrap(desk["tickets"] as? [[String: Any]])
            tickets[0]["day"] = Int.max
            desk["tickets"] = tickets
            archive["desk"] = desk
        }
        try rejected { archive in
            var shows = try XCTUnwrap(archive["programs"] as? [String: Any])
            shows["bookings"] = [["party": "Couples", "venue": "Pool deck", "seats": Int.max]]
            archive["programs"] = shows
        }
        try rejected { archive in
            var kitchen = try XCTUnwrap(archive["breakfast"] as? [String: Any])
            kitchen["standing"] = [["party": "Family parties", "style": "Cooked breakfast", "delivery": "Cabin door", "quantity": -1]]
            archive["breakfast"] = kitchen
        }
    }
}
