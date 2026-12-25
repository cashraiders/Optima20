import Foundation

enum HotelLinenPriority: String, CaseIterable, Codable, Identifiable {
    case rooms = "Cabin service first", guests = "Guest requests first"
    var id: Self { self }
}

struct HotelWatchSheet: Equatable {
    let linen: HotelLinenRun
    let cabins: HotelCabinRun
    let desk: HotelDispatch
    let trays: HotelCartRun
    let audience: HotelAudience
    let programCost: Int
    let ratings: [HotelParty: Int]

    var rawCost: Int { linen.expense + cabins.expense + desk.expense + trays.expense + programCost }
    var invoice: Int { min(180, rawCost) }
    var meanRating: Int { ratings.values.reduce(0, +) / max(1, ratings.count) }

    func moodEffect() -> Int {
        switch meanRating { case 90...: 2; case 78..<90: 1; case 66..<78: 0; case 54..<66: -1; case 42..<54: -2; case 32..<42: -3; default: -4 }
    }

    func expenseLines() -> [(String, Int)] {
        [("Laundry", linen.expense), ("Housekeeping", cabins.expense), ("Guest requests", desk.expense),
         ("Breakfast trays", trays.expense), ("Guest programs", programCost)]
    }

    func ledgerNote() -> String {
        let covers = HotelVenue.allCases.reduce(0) { $0 + audience.audience($1) }
        return "Hotel: \(cabins.roomsServiced) cabins, \(desk.sent.count) requests, \(trays.total) trays and \(covers) program admissions. Guest review \(meanRating)/100."
    }
}

struct HotelGuestReview: Codable, Equatable, Identifiable {
    let day: Int
    let ratings: [HotelParty: Int]
    let cabins: Int
    let requests: Int
    let admissions: Int
    let trays: Int
    let cost: Int
    let mood: Int
    var id: Int { day }

    init(day: Int, sheet: HotelWatchSheet) {
        self.day = day
        ratings = sheet.ratings
        cabins = sheet.cabins.roomsServiced
        requests = sheet.desk.sent.count
        admissions = HotelVenue.allCases.reduce(0) { $0 + sheet.audience.audience($1) }
        trays = sheet.trays.total
        cost = sheet.invoice
        mood = sheet.moodEffect()
    }

    func verify(_ voyage: WakeVoyage) throws {
        guard (1...voyage.day).contains(day), Set(ratings.keys) == Set(HotelParty.allCases),
              ratings.values.allSatisfy({ (0...100).contains($0) }),
              (0...60).contains(cabins), (0...12).contains(requests), (0...120).contains(admissions),
              (0...26).contains(trays), (0...180).contains(cost), (-4...2).contains(mood) else { throw WakeArchiveFault.invalid }
    }
}

struct HotelStation: Codable, Equatable, StationProgram {
    var manifest: HotelManifest
    var housekeeping: HotelHousekeeping
    var laundry: HotelLaundry
    var desk: HotelGuestDesk
    var breakfast: HotelBreakfast
    var programs: HotelPrograms
    var linenPriority: HotelLinenPriority = .rooms
    private(set) var reviews: [HotelGuestReview] = []

    static func initial(_ voyage: WakeVoyage) -> Self {
        let manifest = HotelManifest()
        return Self(manifest: manifest, housekeeping: .board(voyage, manifest: manifest),
                    laundry: .board(voyage), desk: HotelGuestDesk(tickets: HotelGuestDesk.arrivals(on: voyage.day, voyage: voyage)),
                    breakfast: HotelBreakfast(), programs: HotelPrograms())
    }

    func validate(for voyage: WakeVoyage) throws {
        guard (1...14).contains(voyage.days), (1...voyage.days).contains(voyage.day),
              reviews.count <= voyage.day else { throw WakeArchiveFault.invalid }
        try reviews.forEach { try $0.verify(voyage) }
        if let latest = reviews.last?.day {
            guard latest >= voyage.day - 1,
                  zip(reviews, reviews.dropFirst()).allSatisfy({ $0.day + 1 == $1.day }) else { throw WakeArchiveFault.invalid }
        }
        try manifest.checkRoomingList(voyage)
        try housekeeping.checkCabins(voyage, manifest: manifest)
        try laundry.checkInventory()
        // The atomic close can validate the rolled station before its owning voyage advances.
        let rolled = reviews.last?.day == voyage.day
        try desk.checkRequests(voyage, through: min(voyage.days, voyage.day + (rolled ? 1 : 0)))
        try breakfast.checkOrders()
        try programs.checkBookings(manifest, voyage: voyage)
    }

    mutating func upgrade(_ party: HotelParty, from grade: HotelCabin, voyage: WakeVoyage) -> Bool {
        guard !voyage.isComplete, housekeeping.mayUpgrade(party, from: grade, manifest: manifest, voyage: voyage),
              manifest.moveUp(party, from: grade, voyage: voyage) else { return false }
        housekeeping.recordVacancy(grade, capacity: manifest.berths(grade, voyage: voyage))
        return true
    }

    func serviceOrders(_ voyage: WakeVoyage, kits: Int, trayMinutes: Int) -> (HotelCabinRun, HotelDispatch) {
        switch linenPriority {
        case .rooms:
            let rooms = housekeeping.cleaningPlan(voyage, linen: kits)
            return (rooms, desk.dispatch(voyage, availableLinen: kits - rooms.kitsUsed, trayMinutes: trayMinutes))
        case .guests:
            let requests = desk.dispatch(voyage, availableLinen: kits, trayMinutes: trayMinutes)
            return (housekeeping.cleaningPlan(voyage, linen: kits - requests.kits), requests)
        }
    }

    func sentiment(_ party: HotelParty, voyage: WakeVoyage, rooms: HotelCabinRun, requests: HotelDispatch,
                   audience: HotelAudience, trays: HotelCartRun) -> Int {
        let cleanliness = housekeeping.serviceRatio(after: rooms)
        let active = desk.countOpen(for: party)
        let fulfilled = desk.guestsServed(party, by: requests)
        let waiting = desk.tickets.filter { $0.party == party && !requests.sent.contains($0.id) && $0.isDue(on: voyage.day) }.count
        let engagement = HotelVenue.allCases.reduce(0) { $0 + audience.audience($1, party: party) }
        let passengers = manifest.passengers(in: party, voyage: voyage)
        let service = active == 0 ? 8 : 10 * fulfilled / active
        let breakfastService = (trays.delivered[party] ?? 0) - max(0, breakfast.order(for: party).quantity - (trays.delivered[party] ?? 0))
        let quality = housekeeping.service == .deep ? 4 : (housekeeping.service == .touchUp ? -4 : 0)
        let roomBonus = min(3, manifest.upgradedRooms(party))
        let bookingsMissed = HotelVenue.allCases.reduce(0) { $0 + programs.requested(party, at: $1) - audience.reservedSeats($1, party: party) }
        let result = 38 + cleanliness / 4 + service + min(16, 24 * engagement / max(1, passengers)) + quality
            + roomBonus + min(4, breakfastService) - min(14, waiting * 4) - min(8, bookingsMissed)
        return min(100, max(0, result))
    }

    func watchSheet(_ voyage: WakeVoyage) -> HotelWatchSheet {
        let linen = laundry.runSheet(voyage)
        let trays = breakfast.dispatch(voyage, manifest: manifest)
        let (rooms, requests) = serviceOrders(voyage, kits: linen.kitsOnShelf, trayMinutes: trays.usedMinutes)
        let bookings = programs.confirmed(voyage, manifest: manifest)
        let crowd = programs.admitWalkIns(voyage, manifest: manifest, confirmed: bookings)
        let ratings = Dictionary(uniqueKeysWithValues: HotelParty.allCases.map { party in
            (party, sentiment(party, voyage: voyage, rooms: rooms, requests: requests, audience: crowd, trays: trays))
        })
        return HotelWatchSheet(linen: linen, cabins: rooms, desk: requests, trays: trays, audience: crowd,
                              programCost: programs.productionCost(crowd, voyage: voyage), ratings: ratings)
    }

    func outcome(for voyage: WakeVoyage) -> StationOutcome {
        let sheet = watchSheet(voyage)
        return StationOutcome(cost: sheet.invoice, mood: sheet.moodEffect(), summary: sheet.ledgerNote())
    }

    mutating func close(_ voyage: WakeVoyage) {
        guard !voyage.isComplete, (reviews.last?.day ?? 0) < voyage.day else { return }
        let sheet = watchSheet(voyage)
        reviews.append(HotelGuestReview(day: voyage.day, sheet: sheet))
        laundry.settle(sheet.linen, issued: sheet.cabins.kitsUsed + sheet.desk.kits)
        housekeeping.roll(sheet.cabins, voyage: voyage, manifest: manifest)
        desk.carryForward(sheet.desk, voyage: voyage)
        programs.clearAfterCurtain()
    }

    func ratingChange(_ party: HotelParty, in sheet: HotelWatchSheet) -> Int? {
        guard let today = sheet.ratings[party], let previous = reviews.last?.ratings[party] else { return nil }
        return today - previous
    }

    func lowestCohort(in sheet: HotelWatchSheet) -> HotelParty? {
        HotelParty.allCases.min { (sheet.ratings[$0] ?? 0) < (sheet.ratings[$1] ?? 0) }
    }

    func reviewTrend(_ party: HotelParty) -> [Int] {
        reviews.compactMap { $0.ratings[party] }
    }

    func lifetimeTotals() -> (expense: Int, cabins: Int, admissions: Int) {
        reviews.reduce((0, 0, 0)) { ($0.0 + $1.cost, $0.1 + $1.cabins, $0.2 + $1.admissions) }
    }

    func deskLinen(_ sheet: HotelWatchSheet) -> Int {
        linenPriority == .guests ? sheet.linen.kitsOnShelf : sheet.linen.kitsOnShelf - sheet.cabins.kitsUsed
    }

    func tomorrowLinen(_ voyage: WakeVoyage) -> Int {
        guard voyage.day < voyage.days else { return 0 }
        return HotelCabin.allCases.reduce(0) { $0 + housekeeping.nextRequests($1, after: voyage.day, voyage: voyage, manifest: manifest) } * housekeeping.service.linenKits
    }
}
