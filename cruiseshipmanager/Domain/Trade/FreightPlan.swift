import Foundation

struct FreightShift: Codable, Equatable, Identifiable {
    let day: Int
    let final: Bool
    let access: Int
    let crew: Int
    let heat: Int
    let swell: Int
    var id: Int { day }

    init(_ call: TradeCall) {
        day = call.day
        final = call.last == call.day
        access = call.pier ? call.minutes : 0
        crew = call.hands
        heat = call.air.warmth
        swell = call.air.swell
    }

    func verify(_ voyage: WakeVoyage, expecting expected: Int) throws {
        let air = HarborAir.sample(voyage, day: expected)
        guard day == expected, final == (day == voyage.days), (0...720).contains(access),
              access == 0 || voyage.isPortCall(day: day), (0...12).contains(crew),
              heat == air.warmth, swell == air.swell else { throw WakeArchiveFault.invalid }
    }

    func liftLimit(_ plan: FreightPlan) -> Int {
        guard access > 0 else { return 0 }
        let shifts = min(plan.gangs, 1 + crew / 2)
        let nominal = (plan.extended ? 60 : 38) * shifts
        return min(access / 2, max(0, nominal - max(0, swell - 11)))
    }

    func hire(_ plan: FreightPlan) -> Int {
        if access == 0 { return 0 }
        return plan.gangs * (plan.extended ? 13 : 7)
    }

    func noise(_ plan: FreightPlan, minutes: Int) -> Int {
        if minutes == 0 { return 0 }
        if plan.quiet { return minutes > 95 ? -1 : 0 }
        return minutes >= 75 ? -2 : (minutes >= 40 ? -1 : 0)
    }

    func dockMinutes(_ base: Int, plan: FreightPlan) -> Int {
        let quietDelay = plan.quiet ? (base + 3) / 4 : 0
        return base + quietDelay + (swell > 17 ? 3 : 0)
    }
}

enum FreightPriority: String, Codable, CaseIterable {
    case oldest = "Oldest due", penalty = "Risk first", fastest = "Quick lifts"

    func precedes(_ a: FreightLoad, _ b: FreightLoad, hold: FreightHold, day: Int) -> Bool {
        switch self {
        case .oldest:
            if a.contract.due != b.contract.due { return a.contract.due < b.contract.due }
        case .penalty:
            let x = a.urgency(day), y = b.urgency(day)
            if x != y { return x > y }
        case .fastest:
            let x = a.handlingTime(blockedBy: hold.obstruction(a)), y = b.handlingTime(blockedBy: hold.obstruction(b))
            if x != y { return x < y }
        }
        // Unload the outermost parcel first on equal priority.
        return hold.obstruction(a) < hold.obstruction(b)
    }
}

enum FreightPolicy: String, Codable, CaseIterable {
    case custom = "Manual", margin = "Earnings", community = "Island service", gentle = "Low handling"

    func score(_ offer: FreightContract) -> Int {
        switch self {
        case .custom: return 0
        case .margin: return offer.fee * 100 / (offer.pallets * (offer.due - offer.pickup))
        case .community: return (offer.kind == .mail ? 100 : 0) + 60 - offer.pallets * 4 - offer.due
        case .gentle: return 100 - offer.kind.handling(offer.pallets)
        }
    }

    func rank(_ offers: [FreightContract]) -> [FreightContract] {
        offers.sorted { score($0) > score($1) }
    }
}

struct FreightPick: Codable, Equatable, Identifiable {
    let code: Int
    var bay: FreightBay
    var id: Int { code }
}

struct FreightPlan: Codable, Equatable {
    var policy = FreightPolicy.margin
    var priority = FreightPriority.oldest
    var gangs = 2
    var extended = false
    var quiet = true
    var care = FreightProtection()
    var picks: [FreightPick] = []
    var release: [Int] = []
    var expressID: Int?
    var reserve = 1

    func verify(exchange: FreightExchange, day: Int, hold: FreightHold) throws {
        guard (1...3).contains(gangs), (0...5).contains(reserve),
              picks.count <= FreightKind.allCases.count,
              Set(picks.map(\.code)).count == picks.count, release.count <= hold.loads.count,
              Set(release).count == release.count, Set(release).isSubset(of: Set(hold.loads.map(\.id))),
              expressID.map({ id in hold.loads.contains { $0.id == id } }) ?? true
        else { throw WakeArchiveFault.invalid }
        if !picks.isEmpty {
            guard policy == .custom, let pickup = exchange.sailing(onOrAfter: day) else { throw WakeArchiveFault.invalid }
            let offers = exchange.offers(on: pickup)
            guard picks.allSatisfy({ pick in
                offers.contains { $0.id == pick.code && pick.bay.qualify($0) == nil }
            }) else { throw WakeArchiveFault.invalid }
        }
    }

    mutating func mode(_ value: FreightPolicy) {
        policy = value
        if policy != .custom { picks.removeAll() }
    }

    mutating func book(_ offer: FreightContract, bay: FreightBay) {
        guard bay.qualify(offer) == nil else { return }
        mode(.custom)
        picks.removeAll { $0.id == offer.id }
        picks.append(.init(code: offer.id, bay: bay))
    }

    mutating func withdraw(_ item: Int) {
        picks.removeAll { $0.id == item }
        policy = .custom
    }

    mutating func prioritize(_ item: Int) {
        guard let i = picks.firstIndex(where: { $0.id == item }) else { return }
        picks.insert(picks.remove(at: i), at: 0)
    }

    mutating func flagReturn(_ item: Int) {
        if release.contains(item) { release.removeAll { $0 == item } }
        else { release.append(item) }
    }

    mutating func reset(after day: Int, aboard hold: FreightHold) {
        picks.removeAll { $0.code / 10 <= day }
        let active = Set(hold.loads.map(\.id))
        release.removeAll { !active.contains($0) }
        if let expressID, !active.contains(expressID) { self.expressID = nil }
    }

    func sequence(_ hold: FreightHold, on day: Int) -> [FreightLoad] {
        let pending = hold.loads.filter { $0.contract.due <= day || release.contains($0.id) }
        return pending.sorted { lhs, rhs in
            if (lhs.id == expressID) != (rhs.id == expressID) { return lhs.id == expressID }
            return priority.precedes(lhs, rhs, hold: hold, day: day)
        }
    }

    func priorityList(_ offers: [FreightContract]) -> [FreightContract] {
        if policy != .custom { return policy.rank(offers) }
        return picks.compactMap { choice in offers.first { $0.id == choice.id } }
    }

    func bay(for offer: FreightContract, hold: FreightHold) -> FreightBay? {
        if policy == .custom { return picks.first { $0.id == offer.id }?.bay }
        return hold.preferBay(offer)
    }
}
