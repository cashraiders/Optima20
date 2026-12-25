import Foundation

enum HotelVenue: String, Codable, CaseIterable, Identifiable {
    case theater = "Meridia Theater", pool = "Pool deck", salon = "Observation salon"
    var id: Self { self }

    var symbol: String {
        switch self { case .theater: "theatermasks"; case .pool: "water.waves"; case .salon: "paintpalette" }
    }
    var department: WakeDepartment { self == .pool ? .pools : .entertainment }

    func playbill() -> [HotelActivity] { HotelActivity.allCases.filter { $0.venue == self } }
}

enum HotelSlot: String, CaseIterable, Codable, Identifiable {
    case morning = "Morning", afternoon = "Afternoon", evening = "Evening"
    var id: Self { self }
}

enum HotelActivity: String, Codable, CaseIterable, Identifiable {
    case orchestra = "Deck orchestra", film = "Travel cinema", comedy = "Comedy hour"
    case swim = "Family swim", laps = "Quiet laps", games = "Pool games"
    case watercolor = "Watercolor studio", portTalk = "Port briefing", dance = "Social dance"
    var id: Self { self }

    var venue: HotelVenue {
        switch self {
        case .orchestra, .film, .comedy: .theater
        case .swim, .laps, .games: .pool
        case .watercolor, .portTalk, .dance: .salon
        }
    }

    var hostsNeeded: Int {
        switch self { case .orchestra, .games, .dance: 3; case .comedy, .swim, .watercolor: 2; default: 1 }
    }
    var supplyCost: Int {
        switch self { case .orchestra: 8; case .games, .watercolor: 6; case .dance, .swim: 4; default: 2 }
    }

    func affinity(_ party: HotelParty) -> Int {
        switch (self, party) {
        case (.games, .families), (.swim, .families), (.comedy, .families),
             (.dance, .couples), (.orchestra, .couples), (.portTalk, .explorers),
             (.film, .explorers), (.watercolor, .leisure), (.laps, .leisure): 4
        case (.games, .leisure), (.dance, .families), (.laps, .families), (.orchestra, .explorers): 1
        default: 2
        }
    }
}

enum HotelAdmission: String, Codable, CaseIterable, Identifiable {
    case queue = "Booking order", balanced = "Share seats", standby = "Keep walk-in seats"
    var id: Self { self }
}

struct HotelVenueCard: Codable, Equatable {
    var activity: HotelActivity
    var slot: HotelSlot
    var admission: HotelAdmission = .queue
    var open = true

    static func opening(_ venue: HotelVenue) -> Self {
        switch venue {
        case .theater: Self(activity: .orchestra, slot: .evening)
        case .pool: Self(activity: .swim, slot: .afternoon)
        case .salon: Self(activity: .portTalk, slot: .morning)
        }
    }

    func capacity(_ voyage: WakeVoyage, extraHost: Bool) -> Int {
        guard open else { return 0 }
        let venue = activity.venue
        let assignment = voyage.allocation(for: venue.department)
        let staff = assignment.crew + (extraHost ? 1 : 0)
        guard staff >= activity.hostsNeeded else { return 0 }
        let base: Int
        switch venue { case .theater: base = 13; case .pool: base = 8; case .salon: base = 5 }
        let seasonal = venue == .pool && voyage.route == .nordic ? 3 : 0
        return min(40, max(0, base + (staff - activity.hostsNeeded) * 2 + assignment.budget / 180 - seasonal))
    }

    func demand(from party: HotelParty, manifest: HotelManifest, voyage: WakeVoyage) -> Int {
        let interest = activity.affinity(party)
        let shift = (slot == .morning && party == .explorers) || (slot == .evening && party == .couples) ? 2 : 0
        let port = voyage.day == 1 || voyage.day == voyage.days
        let land = port && party == .explorers && activity != .portTalk ? 2 : 0
        let crowd = manifest.passengers(in: party, voyage: voyage)
        return min(crowd, max(0, (crowd * interest + 5) / 10 + shift - land))
    }

    func bookableSeats(_ voyage: WakeVoyage, extraHost: Bool) -> Int {
        let places = capacity(voyage, extraHost: extraHost)
        return admission == .standby ? places - places / 4 : places
    }
}

struct HotelSeatRequest: Codable, Equatable, Identifiable {
    let party: HotelParty
    let venue: HotelVenue
    var seats: Int
    var id: String { party.rawValue + "/" + venue.rawValue }
}

struct HotelAudience: Equatable {
    var reserved: [HotelVenue: [HotelParty: Int]] = [:]
    var walkIns: [HotelVenue: [HotelParty: Int]] = [:]

    func reservedSeats(_ venue: HotelVenue, party: HotelParty? = nil) -> Int {
        if let party { return reserved[venue]?[party] ?? 0 }
        return reserved[venue]?.values.reduce(0, +) ?? 0
    }

    func arrivals(_ venue: HotelVenue, party: HotelParty? = nil) -> Int {
        if let party { return walkIns[venue]?[party] ?? 0 }
        return walkIns[venue]?.values.reduce(0, +) ?? 0
    }

    func audience(_ venue: HotelVenue, party: HotelParty? = nil) -> Int {
        reservedSeats(venue, party: party) + arrivals(venue, party: party)
    }

    func busyGuests(_ party: HotelParty, in slot: HotelSlot, programs: HotelPrograms) -> Int {
        HotelVenue.allCases.filter { programs.card($0).slot == slot }.reduce(0) { $0 + audience($1, party: party) }
    }
}

struct HotelPrograms: Codable, Equatable {
    private(set) var changes: [HotelVenue: HotelVenueCard] = [:]
    private(set) var bookings: [HotelSeatRequest] = []
    private(set) var extraHost: HotelVenue?

    func card(_ venue: HotelVenue) -> HotelVenueCard { changes[venue] ?? .opening(venue) }

    mutating func schedule(_ activity: HotelActivity, in slot: HotelSlot) {
        let venue = activity.venue
        var item = card(venue)
        item.activity = activity
        item.slot = slot
        changes[venue] = item
    }

    mutating func setAdmission(_ policy: HotelAdmission, for venue: HotelVenue) {
        var item = card(venue)
        item.admission = policy
        changes[venue] = item
    }

    mutating func setOpen(_ open: Bool, for venue: HotelVenue) {
        var item = card(venue)
        item.open = open
        changes[venue] = item
        if !open, extraHost == venue { extraHost = nil }
    }

    mutating func assignHost(to venue: HotelVenue?, voyage: WakeVoyage) -> Bool {
        guard venue != extraHost else { return false }
        if let venue {
            guard card(venue).open, voyage.allocation(for: .crew).crew >= 2 else { return false }
        }
        extraHost = venue
        return true
    }

    func hasRelief(_ venue: HotelVenue, voyage: WakeVoyage) -> Bool {
        extraHost == venue && voyage.allocation(for: .crew).crew >= 2
    }

    func requested(_ party: HotelParty, at venue: HotelVenue) -> Int {
        bookings.first { $0.party == party && $0.venue == venue }?.seats ?? 0
    }

    func waiting(_ venue: HotelVenue, audience: HotelAudience) -> Int {
        bookings.filter { $0.venue == venue }.reduce(0) { $0 + $1.seats } - audience.reservedSeats(venue)
    }

    func couldBook(_ amount: Int, for party: HotelParty, at venue: HotelVenue, manifest: HotelManifest, voyage: WakeVoyage) -> Bool {
        guard amount >= 0, amount <= manifest.passengers(in: party, voyage: voyage),
              amount != requested(party, at: venue) else { return false }
        return card(venue).open || amount < requested(party, at: venue)
    }

    mutating func book(_ amount: Int, for party: HotelParty, at venue: HotelVenue, manifest: HotelManifest, voyage: WakeVoyage) -> Bool {
        guard couldBook(amount, for: party, at: venue, manifest: manifest, voyage: voyage) else { return false }
        if let index = bookings.firstIndex(where: { $0.venue == venue && $0.party == party }) {
            if amount == 0 { bookings.remove(at: index) } else { bookings[index].seats = amount }
        } else {
            bookings.append(HotelSeatRequest(party: party, venue: venue, seats: amount))
        }
        return true
    }

    mutating func givePrecedence(_ party: HotelParty, at venue: HotelVenue) -> Bool {
        guard let index = bookings.firstIndex(where: { $0.venue == venue && $0.party == party }), index > 0 else { return false }
        let moved = bookings.remove(at: index)
        bookings.insert(moved, at: 0)
        return true
    }

    func availableGuests(_ party: HotelParty, for venue: HotelVenue, aboard manifest: HotelManifest,
                         voyage: WakeVoyage, audience: HotelAudience) -> Int {
        manifest.passengers(in: party, voyage: voyage) - audience.busyGuests(party, in: card(venue).slot, programs: self)
    }

    private func seat(_ request: HotelSeatRequest, maximum: Int, audience: inout HotelAudience,
                      manifest: HotelManifest, voyage: WakeVoyage) -> Int {
        let venue = request.venue
        let room = card(venue).bookableSeats(voyage, extraHost: hasRelief(venue, voyage: voyage)) - audience.reservedSeats(venue)
        let guests = availableGuests(request.party, for: venue, aboard: manifest, voyage: voyage, audience: audience)
        let pending = request.seats - audience.reservedSeats(venue, party: request.party)
        let seats = max(0, min(pending, maximum, room, guests))
        if seats > 0 { audience.reserved[venue, default: [:]][request.party, default: 0] += seats }
        return seats
    }

    func confirmed(_ voyage: WakeVoyage, manifest: HotelManifest) -> HotelAudience {
        var result = HotelAudience()
        // Shared-seating programs release a seat per group per pass. Other programs release one block.
        var seated: Int
        repeat {
            seated = 0
            for request in bookings {
                let maximum = card(request.venue).admission == .balanced ? 1 : request.seats
                seated += seat(request, maximum: maximum, audience: &result, manifest: manifest, voyage: voyage)
            }
        } while seated > 0
        return result
    }

    func expectedCrowd(_ venue: HotelVenue, manifest: HotelManifest, voyage: WakeVoyage) -> Int {
        let item = card(venue)
        return HotelParty.allCases.reduce(0) { sum, party in
            sum + max(requested(party, at: venue), item.demand(from: party, manifest: manifest, voyage: voyage))
        }
    }

    func admitWalkIns(_ voyage: WakeVoyage, manifest: HotelManifest, confirmed: HotelAudience) -> HotelAudience {
        var result = confirmed
        for venue in HotelVenue.allCases {
            let item = card(venue)
            var room = item.capacity(voyage, extraHost: hasRelief(venue, voyage: voyage)) - result.audience(venue)
            let groups = HotelParty.allCases.sorted {
                if item.activity.affinity($0) == item.activity.affinity($1) { return $0.rawValue < $1.rawValue }
                return item.activity.affinity($0) > item.activity.affinity($1)
            }
            for party in groups where room > 0 {
                let unbooked = max(0, item.demand(from: party, manifest: manifest, voyage: voyage) - result.reservedSeats(venue, party: party))
                let free = availableGuests(party, for: venue, aboard: manifest, voyage: voyage, audience: result)
                let granted = min(room, free, unbooked)
                result.walkIns[venue, default: [:]][party, default: 0] += granted
                room -= granted
            }
        }
        return result
    }

    func productionCost(_ audience: HotelAudience, voyage: WakeVoyage) -> Int {
        HotelVenue.allCases.reduce(0) { sum, venue in
            let count = audience.audience(venue)
            guard count > 0 else { return sum }
            return sum + card(venue).activity.supplyCost + count / 8 + (hasRelief(venue, voyage: voyage) ? 4 : 0)
        }
    }

    func utilization(_ venue: HotelVenue, audience: HotelAudience, voyage: WakeVoyage) -> Int {
        let seats = card(venue).capacity(voyage, extraHost: hasRelief(venue, voyage: voyage))
        return seats == 0 ? 0 : audience.audience(venue) * 100 / seats
    }

    func conflictNote(_ venue: HotelVenue) -> String? {
        let item = card(venue)
        guard item.open else { return nil }
        let overlaps = HotelVenue.allCases.filter { $0 != venue && card($0).open && card($0).slot == item.slot }
        guard !overlaps.isEmpty else { return nil }
        return "Guests also have " + overlaps.map { $0.rawValue.lowercased() }.joined(separator: " and ") + " in this time slot."
    }

    mutating func clearAfterCurtain() {
        bookings.removeAll()
        extraHost = nil
    }

    func checkBookings(_ manifest: HotelManifest, voyage: WakeVoyage) throws {
        guard changes.allSatisfy({ $0.key == $0.value.activity.venue }),
              bookings.count <= HotelParty.allCases.count * HotelVenue.allCases.count,
              Set(bookings.map(\.id)).count == bookings.count,
              extraHost.map({ card($0).open }) ?? true else { throw WakeArchiveFault.invalid }
        for item in bookings where !(1...manifest.passengers(in: item.party, voyage: voyage)).contains(item.seats) {
            throw WakeArchiveFault.invalid
        }
    }
}
