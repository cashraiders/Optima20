import Foundation

struct ShoreCallRecord: Codable, Equatable, Identifiable {
    let day: Int
    let port: String
    let booked: Int
    let served: Int
    let held: Int
    let late: Int
    let guestMinutes: Int
    let bill: Int
    let rating: Int
    var id: Int { day }

    func verify(day expected: Int) throws {
        guard day == expected, (1...48).contains(port.count), (0...300).contains(booked),
              served >= 0, served <= booked, (0...360).contains(held), (0...served).contains(late),
              (0...1_000_000).contains(guestMinutes), (0...180).contains(bill),
              (0...100).contains(rating) else { throw WakeArchiveFault.invalid }
    }
}

struct ShoreRun {
    let call: PortAlmanac
    let plan: PortApproach
    let manifest: ExcursionManifest
    let groups: [LandingParty]
    let record: ShoreCallRecord

    init(call: PortAlmanac, plan: PortApproach, manifest: ExcursionManifest) {
        self.call = call
        self.plan = plan
        self.manifest = manifest
        let dispatch = PierDispatch(call: call, plan: plan)
        let parties = dispatch.build(manifest)
        groups = parties
        let limit = call.lastBoarding(plan)
        let held = parties.map { $0.delay(after: limit) }.max() ?? 0
        let late = parties.reduce(0) { $0 + ($1.inbound > limit ? $1.size : 0) }
        let minutes = parties.reduce(0) { $0 + $1.passengerMinutes(crossing: call.crossingTime(plan)) }
        let boarded = parties.reduce(0) { $0 + $1.size }
        let demand = call.alongside ? LandingTour.allCases.reduce(0) { $0 + $1.expectedGuests(call) } : 0
        let charge = Self.price(plan, parties: parties, call: call, manifest: manifest, held: held)
        let rating = Self.satisfaction(call, manifest: manifest, groups: parties, minutes: minutes, late: late, demand: demand)
        record = ShoreCallRecord(day: call.day, port: call.portName(), booked: demand, served: boarded,
                                 held: min(360, held), late: late, guestMinutes: minutes, bill: charge, rating: rating)
    }

    private static func price(_ plan: PortApproach, parties: [LandingParty], call: PortAlmanac,
                              manifest: ExcursionManifest, held: Int) -> Int {
        let fees = manifest.orders.reduce(0) { sum, order in
            let count = parties.filter { $0.tour == order.tour }.reduce(0) { $0 + $1.size }
            return sum + order.groupCost(count)
        }
        let overtime = min(40, (held + 4) / 5 * 4)
        return min(180, call.contractCost(plan) + fees + overtime)
    }

    private static func satisfaction(_ call: PortAlmanac, manifest: ExcursionManifest, groups: [LandingParty],
                                     minutes: Int, late: Int, demand: Int) -> Int {
        let total = groups.reduce(0) { $0 + $1.size }
        guard total > 0 else { return 0 }
        let guided = Set(manifest.orders.filter(\.guide).map(\.tour))
        let enjoyment = groups.reduce(0) { result, group in
            result + min(100, group.tour.appeal(call) + (guided.contains(group.tour) ? 10 : 0)) * group.size
        }
        let access = 55 * total / max(1, demand)
        let experience = enjoyment * 45 / (100 * total)
        let friction = min(30, minutes / (5 * total)) + 35 * late / total
        return min(100, max(0, access + experience - friction))
    }

    func guestImpact() -> Int {
        guard call.alongside else { return 0 }
        return switch record.rating {
        case 84...: 2
        case 72...: 1
        case 57...: 0
        case 42...: -1
        case 25...: -2
        case 1...: -3
        default: -4
        }
    }

    func boarded(_ tour: LandingTour) -> Int {
        groups.reduce(0) { $0 + ($1.tour == tour ? $1.size : 0) }
    }

    func longestQueue() -> LandingParty? {
        groups.max { $0.wait < $1.wait }
    }

    func lastReturn() -> LandingParty? {
        groups.max { $0.inbound < $1.inbound }
    }

    func spillover() -> Int {
        guard call.alongside else { return max(0, call.recovery - 120) }
        let overrun = record.held + plan.extend + max(0, call.openTime(plan) - call.lastBoarding(plan))
        let recovery = max(0, 575 - call.passageTime(plan.pace)) / 3
        return min(360, max(0, overrun - recovery))
    }

    func feasibility(_ tour: LandingTour) -> String {
        guard let item = manifest.orders.first(where: { $0.tour == tour }) else { return "No reservation" }
        if let message = item.qualify(call, plan: plan) { return message }
        let missed = item.target(call) - boarded(tour)
        if missed > 0 { return "\(missed) reserved places miss the gate cutoff." }
        let unbooked = tour.expectedGuests(call) - item.target(call)
        return unbooked > 0 ? "\(unbooked) guests on the waitlist." : "All requests fit the schedule."
    }
}

enum HarborAim: String, CaseIterable {
    case guests = "Guest rating", spend = "Lower cost", time = "On time"
}

struct ApproachComparison: Identifiable {
    let option: PortApproach
    let score: ShoreCallRecord
    let minutes: Int
    var id: String { option.pace.rawValue + option.berth.rawValue }

    func beats(_ other: Self, goal: HarborAim) -> Bool {
        switch goal {
        case .guests:
            if score.rating != other.score.rating { return score.rating > other.score.rating }
        case .spend:
            if (score.served == 0) != (other.score.served == 0) { return score.served > 0 }
            if score.bill != other.score.bill { return score.bill < other.score.bill }
        case .time:
            if minutes != other.minutes { return minutes < other.minutes }
            if score.late != other.score.late { return score.late < other.score.late }
        }
        if score.served != other.score.served { return score.served > other.score.served }
        if score.bill != other.score.bill { return score.bill < other.score.bill }
        return id < other.id
    }
}

struct ShoreStation: StationProgram {
    var approach = PortApproach()
    var manifest = ExcursionManifest()
    var delay = 0
    var calls: [ShoreCallRecord] = []

    static func initial(_ voyage: WakeVoyage) -> Self {
        var station = Self()
        let call = PortAlmanac(voyage.nextLanding(), delay: 0)
        if call.weather.swell < 10 && call.congestion >= 45 { station.approach.berth = .launch }
        station.manifest.arrange(.popular, call: call, plan: station.approach)
        return station
    }

    func validate(for voyage: WakeVoyage) throws {
        try approach.check()
        try manifest.validate()
        let closed = voyage.isComplete ? voyage.days : voyage.day - 1
        guard calls.count <= closed, (0...360).contains(delay) else { throw WakeArchiveFault.invalid }
        for (index, record) in calls.enumerated() {
            try record.verify(day: closed - calls.count + index + 1)
        }
    }

    func simulate(_ voyage: WakeVoyage) -> ShoreRun {
        var proposed = voyage
        proposed.shore = self
        return ShoreRun(call: PortAlmanac(proposed, delay: delay), plan: approach, manifest: manifest)
    }

    func outcome(for voyage: WakeVoyage) -> StationOutcome {
        if !voyage.isPortCall(day: voyage.day) {
            return StationOutcome(cost: 0, mood: 0, summary: "At sea. Orders held for the next port. Recovered \(min(delay, 120)) min.")
        }
        let run = simulate(voyage)
        let report = run.record
        return StationOutcome(cost: report.bill, mood: run.guestImpact(),
                              summary: "\(report.port) · \(report.served)/\(report.booked) joined tours, \(report.late) returned late. Next delay \(run.spillover()) min.")
    }

    mutating func close(_ voyage: WakeVoyage) {
        let run = simulate(voyage)
        calls.append(run.record)
        delay = run.spillover()
    }

    func itinerary(_ voyage: WakeVoyage) -> [ShoreCallRecord] {
        var delayMinutes = delay
        return (0...max(0, voyage.days - voyage.day)).map { offset in
            let call = PortAlmanac(voyage, delay: delayMinutes, offset: offset)
            let run = ShoreRun(call: call, plan: approach, manifest: manifest)
            delayMinutes = run.spillover()
            return run.record
        }
    }

    func comparisons(_ voyage: WakeVoyage, orderedBy goal: HarborAim) -> [ApproachComparison] {
        var options: [ApproachComparison] = []
        for pace in SeaPace.allCases {
            for dock in DockChoice.allCases {
                var alternative = approach
                alternative.pace = pace
                alternative.berth = dock
                var test = self
                test.approach = alternative
                let run = test.simulate(voyage)
                options.append(ApproachComparison(option: alternative, score: run.record, minutes: run.spillover()))
            }
        }
        return options.sorted { $0.beats($1, goal: goal) }
    }

    /// Search complete tour orders, keeping the operator's seat caps, guide choices and berth.
    mutating func optimizeQueue(_ voyage: WakeVoyage) {
        let plan = approach
        var best = simulate(voyage)
        let call = best.call
        func search(_ fixed: [TourReservation], remaining: [TourReservation]) {
            if remaining.isEmpty {
                let run = ShoreRun(call: call, plan: plan, manifest: ExcursionManifest(orders: fixed))
                let a = run.record, b = best.record
                if (a.rating, a.served, -a.guestMinutes) > (b.rating, b.served, -b.guestMinutes) { best = run }
                return
            }
            for item in remaining { search(fixed + [item], remaining: remaining.filter { $0.tour != item.tour }) }
        }
        search([], remaining: manifest.orders)
        manifest = best.manifest
    }
}

extension WakeVoyage {
    /// Preview the next landing on sea days without posting or advancing the watch.
    func nextLanding() -> Self {
        var future = self
        while !future.isPortCall(day: future.day), future.day < future.days {
            future.openNextWatch()
            if let delay = future.shore?.delay { future.shore?.delay = max(0, delay - 120) }
        }
        return future
    }
}
