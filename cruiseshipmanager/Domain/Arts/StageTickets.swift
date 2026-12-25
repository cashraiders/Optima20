import Foundation

enum StageZone: String, Codable, CaseIterable {
    case front = "Front rows", center = "Center", back = "Rear rows"

    func seats(in capacity: Int) -> Int {
        switch self {
        case .front: capacity / 4
        case .center: capacity / 2
        case .back: capacity - capacity / 4 - capacity / 2
        }
    }
}

enum StageChannel: String, CaseIterable, Codable {
    case poster = "Notice board", card = "Cabin card", host = "Meet the cast"

    func reach(_ party: HotelParty) -> Int {
        switch self {
        case .poster: party == .explorers ? 1 : 4
        case .card: party == .families || party == .leisure ? 14 : 8
        case .host: party == .couples || party == .explorers ? 21 : 12
        }
    }

    func cost(_ focus: HotelParty?) -> Int {
        let base = self == .poster ? 2 : self == .card ? 9 : 15
        return base + (focus == nil ? 0 : 6)
    }
}

struct StageTickets: Codable, Equatable {
    var channel: StageChannel = .poster
    var focus: HotelParty?
    var priority = HotelParty.allCases
    var holds: [HotelParty: Int] = [:]
    var preferred: [HotelParty: StageZone] = [:]
    var fillGaps = true
    var together = true

    func check() throws {
        guard priority.count == HotelParty.allCases.count, Set(priority) == Set(HotelParty.allCases),
              holds.values.allSatisfy({ (0...32).contains($0) }) else { throw WakeArchiveFault.invalid }
    }

    mutating func promote(_ party: HotelParty) {
        priority.removeAll { $0 == party }
        priority.insert(party, at: 0)
    }

    func preference(_ party: HotelParty) -> StageZone {
        preferred[party] ?? (party == .families ? .front : party == .explorers ? .back : .center)
    }

    func alternatives(_ party: HotelParty) -> [StageZone] {
        let first = preference(party)
        return [first] + StageZone.allCases.filter { $0 != first }
    }

    func campaign(_ party: HotelParty) -> Int {
        let premium = focus == nil ? 0 : focus == party ? 23 : -4
        return max(0, channel.reach(party) + premium)
    }

    func demand(_ party: HotelParty, at start: Int, plan: StageProgram, voyage: WakeVoyage, buzz: Int) -> Int {
        let initial = plan.show.affinity(party) + campaign(party) + plan.show.localDraw(voyage.route)
        let loss = plan.crowdPenalty(party: party, start: start) + plan.occupancyClash(voyage, start: start, party: party)
        let bonus = (plan.talk && party == .explorers ? 14 : 0) + (voyage.mood - 70) / 3
        return max(0, min(100, initial + bonus + buzz - loss))
    }

    func requests(_ plan: StageProgram, voyage: WakeVoyage, buzz: Int) -> [Int: [HotelParty: Int]] {
        let manifest = voyage.hotel?.manifest ?? HotelManifest()
        var requests: [Int: [HotelParty: Int]] = [:]
        for party in priority {
            let guests = manifest.passengers(in: party, voyage: voyage)
            let calls = plan.starts().map { ($0, demand(party, at: $0, plan: plan, voyage: voyage, buzz: buzz)) }
            let weight = max(100, calls.reduce(0) { $0 + $1.1 })
            for (minute, rate) in calls {
                requests[minute, default: [:]][party] = guests * rate / weight
            }
        }
        return requests
    }

    func distribute(start: Int, capacity: Int, requests: [HotelParty: Int], passes: StageMembership? = nil) -> StageHouse {
        var house = StageHouse(start: start, capacity: capacity, demand: requests)
        if let passes {
            let policy = passes.reservedPolicy(self)
            for party in priority {
                let quantity = min(house.waiting(party), passes.counts[party, default: 0])
                let members = house.place(quantity, for: party, policy: policy)
                house.members[party] = members
            }
        }
        for party in priority {
            let asked = min(house.waiting(party), holds[party, default: 0])
            let amount = house.place(asked, for: party, policy: self)
            house.reserved[party] = amount
        }
        // Unclaimed holds are released. Walk-ins rotate by cabin to avoid starving later groups.
        while house.remaining() > 0 {
            let before = house.remaining()
            for party in priority {
                let cabin = min(party.guestsPerCabin, house.waiting(party))
                if cabin > 0 { _ = house.place(cabin, for: party, policy: self) }
            }
            if before == house.remaining() { break }
        }
        return house
    }

    mutating func share(_ requests: [HotelParty: Int], seats: Int) {
        let asked = requests.values.reduce(0,+)
        var room = min(seats, asked)
        for party in priority {
            let demand = requests[party, default: 0]
            let target = min(32, demand * min(seats, asked) / max(1, asked))
            holds[party] = target
            room -= target
        }
        for party in priority where room > 0 {
            let extra = min(room, min(32, requests[party, default: 0]) - holds[party, default: 0])
            holds[party, default: 0] += extra
            room -= extra
        }
    }
}

struct StageHouse: Identifiable {
    let start, capacity: Int
    let demand: [HotelParty: Int]
    var reserved: [HotelParty: Int] = [:]
    var members: [HotelParty: Int] = [:]
    var rows: [StageZone: [HotelParty: Int]] = [:]
    var id: Int { start }

    func free(_ zone: StageZone) -> Int {
        zone.seats(in: capacity) - rows[zone, default: [:]].values.reduce(0,+)
    }

    func remaining() -> Int {
        StageZone.allCases.reduce(0) { $0 + free($1) }
    }

    func admitted(_ party: HotelParty) -> Int {
        rows.values.reduce(0) { $0 + $1[party, default: 0] }
    }

    func waiting(_ party: HotelParty) -> Int {
        demand[party, default: 0] - admitted(party)
    }

    mutating func place(_ amount: Int, for party: HotelParty, policy: StageTickets) -> Int {
        var left = amount
        for zone in policy.alternatives(party) where left > 0 {
            if !policy.fillGaps && zone != policy.preference(party) { continue }
            let available = free(zone)
            var allocation = min(available, left)
            if policy.together && allocation < waiting(party) {
                allocation -= allocation % party.guestsPerCabin
            }
            if allocation > 0 {
                rows[zone, default: [:]][party, default: 0] += allocation
                left -= allocation
            }
        }
        return amount - left
    }

    func viewScore(party: HotelParty, policy: StageTickets, hall: StageVenue, lights: Int) -> Int {
        let total = StageZone.allCases.reduce(0) { sum, zone in
            let count = rows[zone]?[party] ?? 0
            let penalty = policy.preference(party) == zone ? 0 : 10
            return sum + count * (hall.sightlines(zone, lights: lights) - penalty)
        }
        return total / max(1, admitted(party))
    }

    func seatedOrder(_ zone: StageZone) -> [HotelParty?] {
        var places = [HotelParty?]()
        for party in HotelParty.allCases {
            places += Array(repeating: party, count: rows[zone]?[party] ?? 0)
        }
        places += Array(repeating: nil, count: free(zone))
        return places
    }
}
