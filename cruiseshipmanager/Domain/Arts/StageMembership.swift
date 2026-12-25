import Foundation

/// A membership promises one admission on every scheduled performance day through expiry.
/// Matinées take priority in a double bill. Members use the same physical seats as public sales.
struct StageMembership: Codable, Equatable {
    var counts: [HotelParty: Int] = [:]
    var expiry: [HotelParty: Int] = [:]
    var outreach = false
    var reserveFront = false

    func check(_ voyage: WakeVoyage) throws {
        guard Set(counts.keys) == Set(expiry.keys) else { throw WakeArchiveFault.invalid }
        for (party, seats) in counts {
            guard (1...8).contains(seats), let last = expiry[party], (voyage.day...voyage.days).contains(last),
                  seats <= HotelManifest().passengers(in: party, voyage: voyage) else { throw WakeArchiveFault.invalid }
        }
        guard counts.values.reduce(0,+) <= 16 else { throw WakeArchiveFault.invalid }
    }

    func ceiling(for party: HotelParty, voyage: WakeVoyage) -> Int {
        let issued = counts.filter { $0.key != party }.values.reduce(0,+)
        return min(8, 16 - issued, HotelManifest().passengers(in: party, voyage: voyage))
    }

    mutating func issue(_ amount: Int, to party: HotelParty, through day: Int, voyage: WakeVoyage) {
        guard !voyage.isComplete, (voyage.day...voyage.days).contains(day), amount >= 0,
              amount <= ceiling(for: party, voyage: voyage) else { return }
        counts[party] = amount > 0 ? amount : nil
        expiry[party] = amount > 0 ? day : nil
    }

    func honor(_ requests: [Int: [HotelParty: Int]], plan: StageProgram) -> [Int: [HotelParty: Int]] {
        guard let first = plan.starts().first else { return requests }
        var revised = requests
        for (party, held) in counts {
            let present = requests[first]?[party] ?? 0
            let added = max(0, held - present)
            revised[first, default: [:]][party] = present + added
            if let later = plan.starts().dropFirst().first {
                revised[later, default: [:]][party] = max(0, (requests[later]?[party] ?? 0) - added)
            }
        }
        return revised
    }

    func reservedPolicy(_ tickets: StageTickets) -> StageTickets {
        var policy = tickets
        policy.together = false
        if reserveFront {
            for party in counts.keys { policy.preferred[party] = .front }
        }
        return policy
    }

    func missed(_ party: HotelParty, houses: [StageHouse]) -> Int {
        guard let first = houses.first else { return 0 }
        return max(0, counts[party, default: 0] - first.members[party, default: 0])
    }

    func invoice(_ houses: [StageHouse]) -> Int {
        guard !houses.isEmpty, !counts.isEmpty else { return 0 }
        let replacements = HotelParty.allCases.reduce(0) { $0 + missed($1, houses: houses) }
        return (counts.values.reduce(0,+) + 1) / 2 + replacements * 2 + (outreach ? 8 : 0)
    }

    func retained(_ party: HotelParty, review: StageReview, houses: [StageHouse]) -> Int {
        let booked = counts[party, default: 0]
        if review.requested == 0 { return booked }
        let lost = missed(party, houses: houses)
        let disappointed = review.ratings[party, default: 0] < 60 ? (booked - lost) / 3 : 0
        let saved = outreach ? (lost + disappointed + 1) / 2 : 0
        return booked - lost - disappointed + saved
    }

    mutating func reconcile(_ review: StageReview, houses: [StageHouse]) {
        for party in HotelParty.allCases {
            let staying = retained(party, review: review, houses: houses)
            if staying > 0 && expiry[party, default: 0] > review.day {
                counts[party] = staying
            } else {
                counts[party] = nil
                expiry[party] = nil
            }
        }
    }

    func commitment(_ party: HotelParty, starting day: Int) -> Int {
        guard let end = expiry[party] else { return 0 }
        return max(0, end - day + 1) * counts[party, default: 0]
    }

    func allocation(_ party: HotelParty, day: Int) -> String {
        guard let end = expiry[party], let count = counts[party] else { return "No active passes" }
        return "\(count) passes through day \(end) · \(commitment(party, starting: day)) seat-days"
    }
}

struct StageRenewal {
    let membership: StageMembership
    let report: StageReview
    let houses: [StageHouse]

    func atRisk() -> [HotelParty] {
        HotelParty.allCases.filter { party in
            membership.retained(party, review: report, houses: houses) < membership.counts[party, default: 0]
        }
    }

    func followUp() -> String {
        let lines = atRisk().map { party in
            let saved = membership.retained(party, review: report, houses: houses)
            return "\(party.rawValue) · \(membership.missed(party, houses: houses)) missed · \(saved) likely to stay"
        }
        return (["Day \(report.day) · \(report.show.rawValue)"] + lines).joined(separator: "\n")
    }

    func expected(_ day: Int) -> Int {
        guard day >= report.day else { return 0 }
        var retained = membership
        if day > report.day { retained.reconcile(report, houses: houses) }
        return retained.counts.reduce(0) {
            $0 + (retained.expiry[$1.key, default: 0] >= day ? $1.value : 0)
        }
    }
}

extension StageStation {
    func subscriptionForecast(_ voyage: WakeVoyage) -> [StageRenewal] {
        var route = voyage
        var operation = self
        var list = [StageRenewal]()
        while !route.isComplete, route.day <= route.days {
            let performance = operation.night(route)
            let review = performance.review()
            list.append(.init(membership: operation.membership, report: review, houses: performance.houses))
            operation.close(route)
            if route.day == route.days { break }
            route.openNextWatch()
        }
        return list
    }

    mutating func rewardAudience(_ voyage: WakeVoyage) {
        let archive = StageSeason(records: log)
        let order = HotelParty.allCases.sorted {
            archive.lost($0) > archive.lost($1)
        }
        for party in order where archive.lost(party) > 0 {
            let offer = min(archive.lost(party), membership.ceiling(for: party, voyage: voyage))
            membership.issue(max(offer, membership.counts[party, default: 0]), to: party, through: voyage.days, voyage: voyage)
        }
    }
}
