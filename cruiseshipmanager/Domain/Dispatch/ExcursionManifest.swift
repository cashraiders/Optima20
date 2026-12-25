import Foundation

enum LandingTour: String, CaseIterable, Identifiable, Codable {
    case lanes = "Old town", gallery = "Maritime gallery", ridge = "Headland hike", coach = "Coastal drive"
    var id: Self { self }
    var symbol: String {
        switch self { case .lanes: "building.2"; case .gallery: "building.columns"; case .ridge: "figure.hiking"; case .coach: "bus" }
    }
    var duration: Int {
        switch self { case .lanes: 105; case .gallery: 165; case .ridge: 245; case .coach: 200 }
    }
    var groupLimit: Int { switch self { case .lanes: 20; case .gallery: 18; case .ridge: 12; case .coach: 30 } }

    func expectedGuests(_ call: PortAlmanac) -> Int {
        let sentiment = (call.mood - 70) / 4
        let cycle = (call.day * 7 + call.lane) % 17
        switch self {
        case .lanes: return max(8, 41 + cycle + sentiment - call.weather.rain / 4)
        case .gallery: return max(8, 18 + call.weather.rain / 3 + sentiment + cycle / 2)
        case .ridge: return max(6, (call.route == .nordic ? 37 : 27) - cycle + sentiment - call.weather.wind / 3)
        case .coach: return max(10, (call.day == call.last ? 21 : 47) + sentiment + call.weather.rain / 5 + cycle)
        }
    }

    func timeAshore(_ call: PortAlmanac, privateGuide: Bool) -> Int {
        let delay: Int
        switch self {
        case .lanes: delay = call.weather.rain / 3
        case .gallery: delay = call.congestion / 3
        case .ridge: delay = call.weather.wind + call.weather.rain / 3
        case .coach: delay = call.congestion / 2 + max(0, 10 - call.weather.visibility) * 3
        }
        return duration + delay - (privateGuide ? 15 : 0)
    }

    func appeal(_ call: PortAlmanac) -> Int {
        switch self {
        case .lanes: call.weather.walkComfort(shaded: true)
        case .gallery: min(100, 79 + call.weather.rain / 4)
        case .ridge: call.weather.walkComfort(shaded: false)
        case .coach: min(100, 60 + call.weather.visibility * 3)
        }
    }

    func releaseMinute(_ call: PortAlmanac) -> Int {
        switch self {
        case .gallery: 570 + (call.day.isMultiple(of: 3) ? 30 : 0)
        case .coach: 510 + call.congestion / 3
        case .ridge: 465
        case .lanes: 450
        }
    }

    func restriction(_ call: PortAlmanac) -> String? {
        switch self {
        case .ridge where call.weather.wind > 23 || call.weather.rain > 65: "Trail closed by weather"
        case .coach where call.weather.visibility < 5: "Operator suspended departures"
        default: nil
        }
    }
}

struct TourReservation: Codable, Equatable, Identifiable {
    static let seatLimit = 75
    let tour: LandingTour
    var seats: Int
    var offset = 0
    var guide = false
    var id: LandingTour { tour }

    func earliestDeparture(_ plan: PortApproach, call: PortAlmanac) -> Int {
        max(tour.releaseMinute(call), call.openTime(plan) + offset)
    }

    func latestDeparture(_ plan: PortApproach, call: PortAlmanac) -> Int {
        call.lastBoarding(plan) - plan.returnBuffer - call.crossingTime(plan) * 2 - tour.timeAshore(call, privateGuide: guide)
    }

    func target(_ call: PortAlmanac) -> Int {
        min(seats, tour.expectedGuests(call))
    }

    func groupCost(_ count: Int) -> Int {
        guard count > 0 else { return 0 }
        let groups = (count + tour.groupLimit - 1) / tour.groupLimit
        return groups * (guide ? 5 : 2) + (tour == .coach ? 4 : 0)
    }

    func qualify(_ call: PortAlmanac, plan: PortApproach) -> String? {
        if seats == 0 { return "Bookings paused" }
        if let reason = tour.restriction(call) { return reason }
        if call.openingSeats(plan) == 0 { return "No crossing available" }
        if earliestDeparture(plan, call: call) > latestDeparture(plan, call: call) { return "Too late to return by the cutoff" }
        return nil
    }
}

enum ExcursionPolicy: String, CaseIterable, Codable {
    case popular = "Most requests", shelter = "Weather fit", variety = "Every tour", thrift = "Small groups"
}

struct ExcursionManifest: Equatable, Codable {
    var orders = LandingTour.allCases.map { TourReservation(tour: $0, seats: $0.groupLimit * 2) }

    func validate() throws {
        guard orders.count == LandingTour.allCases.count, Set(orders.map(\.tour)) == Set(LandingTour.allCases),
              orders.allSatisfy({ (0...TourReservation.seatLimit).contains($0.seats) && (0...180).contains($0.offset) && $0.offset.isMultiple(of: 15) })
        else { throw WakeArchiveFault.invalid }
    }

    mutating func promote(_ tour: LandingTour) {
        guard let index = orders.firstIndex(where: { $0.tour == tour }) else { return }
        let entry = orders.remove(at: index)
        orders.insert(entry, at: 0)
    }

    mutating func stagger(_ call: PortAlmanac, plan: PortApproach) {
        var gate = 0
        for index in orders.indices {
            let item = orders[index]
            let cutoff = item.latestDeparture(plan, call: call) - call.openTime(plan)
            orders[index].offset = max(0, min(180, min(gate, cutoff))) / 15 * 15
            let people = item.target(call)
            let capacity = max(1, call.openingSeats(plan))
            gate += (people + capacity - 1) / capacity * call.gateInterval(plan)
        }
    }

    mutating func arrange(_ policy: ExcursionPolicy, call: PortAlmanac, plan: PortApproach) {
        orders = LandingTour.allCases.map { tour in
            var request = TourReservation(tour: tour, seats: min(TourReservation.seatLimit, tour.expectedGuests(call)))
            switch policy {
            case .popular: request.guide = request.seats > 45
            case .shelter:
                request.seats = request.seats * tour.appeal(call) / 100
                request.guide = tour.appeal(call) < 70
            case .variety: request.seats = min(30, request.seats)
            case .thrift: request.seats = min(tour.groupLimit, request.seats)
            }
            if request.qualify(call, plan: plan) != nil { request.seats = 0 }
            return request
        }
        orders.sort { left, right in
            switch policy {
            case .popular: left.seats > right.seats
            case .shelter: left.tour.appeal(call) > right.tour.appeal(call)
            case .variety: left.tour.duration > right.tour.duration
            case .thrift: left.groupCost(left.seats) < right.groupCost(right.seats)
            }
        }
        if policy == .variety || policy == .popular { stagger(call, plan: plan) }
    }
}

struct LandingParty: Identifiable, Equatable {
    let tour: LandingTour
    let size: Int
    let outbound: Int
    let due: Int
    var inbound = 0
    let wait: Int
    var id: String { tour.rawValue + "-" + String(outbound) }

    func delay(after boarding: Int) -> Int {
        max(0, inbound - boarding)
    }

    func passengerMinutes(crossing: Int) -> Int {
        size * (wait + max(0, inbound - due - crossing))
    }
}

/// A departure consumes one gate interval, even if a tour has fewer passengers than the launch.
/// Inbound parties have their own receiving lane but cannot overtake earlier returns.
struct PierDispatch {
    let call: PortAlmanac
    let plan: PortApproach

    func build(_ manifest: ExcursionManifest) -> [LandingParty] {
        let capacity = call.openingSeats(plan)
        guard capacity > 0 else { return [] }
        var pending = manifest.orders.filter { $0.qualify(call, plan: plan) == nil }
        var parties: [LandingParty] = []
        var gate = call.openTime(plan)
        var waiting = Dictionary(uniqueKeysWithValues: pending.map { ($0.tour, $0.target(call)) })
        while !pending.isEmpty {
            guard let earliest = pending.map({ $0.earliestDeparture(plan, call: call) }).min() else { break }
            gate = max(gate, earliest)
            guard let index = pending.firstIndex(where: { $0.earliestDeparture(plan, call: call) <= gate }) else { break }
            let order = pending[index]
            let tour = order.tour
            let size = min(waiting[tour] ?? 0, capacity, tour.groupLimit)
            if size == 0 || gate > order.latestDeparture(plan, call: call) {
                pending.remove(at: index)
                continue
            }
            let ready = gate + call.crossingTime(plan) + tour.timeAshore(call, privateGuide: order.guide)
            let slippage = returnDelay(for: order, departure: gate)
            parties.append(LandingParty(tour: tour, size: size, outbound: gate, due: ready + slippage,
                                        wait: gate - order.earliestDeparture(plan, call: call)))
            waiting[tour] = (waiting[tour] ?? 0) - size
            gate += call.gateInterval(plan)
        }
        return recover(parties)
    }

    private func returnDelay(for order: TourReservation, departure: Int) -> Int {
        let disturbance = (departure / 5 + call.lane + call.weather.wind * 3) % 41
        let surprise = call.weather.rain >= 55 && order.tour == .lanes ? 24 : 0
        return max(0, disturbance + surprise - (order.guide ? 22 : 0))
    }

    private func recover(_ parties: [LandingParty]) -> [LandingParty] {
        var receiving = 0
        var boarded = parties
        for index in parties.indices.sorted(by: { parties[$0].due < parties[$1].due }) {
            receiving = max(receiving, parties[index].due)
            boarded[index].inbound = receiving + call.crossingTime(plan)
            receiving += call.gateInterval(plan)
        }
        return boarded
    }

    func peakAshore(_ parties: [LandingParty]) -> (minute: Int, guests: Int) {
        var peak = (minute: 0, guests: 0)
        for group in parties {
            let guests = parties.reduce(0) { count, item in
                count + (item.outbound <= group.outbound && group.outbound < item.inbound ? item.size : 0)
            }
            if guests > peak.guests { peak = (group.outbound, guests) }
        }
        return peak
    }

    func account(at minute: Int, parties: [LandingParty]) -> (waiting: Int, away: Int, returned: Int) {
        var totals = (waiting: 0, away: 0, returned: 0)
        for group in parties {
            if group.outbound > minute { totals.waiting += group.size }
            else if group.inbound > minute { totals.away += group.size }
            else { totals.returned += group.size }
        }
        return totals
    }
}
