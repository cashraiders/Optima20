import Foundation

enum GalleyCarrier: String, Codable, CaseIterable, Identifiable {
    case tender = "Same-day tender", market = "Market wagon", reefer = "Cold freight"
    var id: Self { self }

    func ships(_ food: GalleyFood) -> Bool { self != .reefer || food.home == .cold }

    func due(after day: Int) -> Int {
        switch self { case .tender: day; case .market: day + 1; case .reefer: day + 2 }
    }

    func quotation(for food: GalleyFood, cases: Int) -> Int {
        switch self {
        case .tender: 8 + cases * (food.casePrice + 2)
        case .market: 4 + cases * food.casePrice
        case .reefer: 3 + cases * max(3, food.casePrice - 2)
        }
    }

    static func offers(food: GalleyFood, day: Int, end: Int) -> [Self] {
        allCases.filter { $0.ships(food) && $0.due(after: day) <= end }
    }
}

struct GalleyFreight: Codable, Equatable, Identifiable {
    let id: Int
    let food: GalleyFood
    let carrier: GalleyCarrier
    let ordered: Int
    let cases: Int
    var due: Int { carrier.due(after: ordered) }
    var units: Int { cases * 6 }
    var price: Int { carrier.quotation(for: food, cases: cases) }

    func valid(through lastDay: Int) -> Bool {
        (1...999).contains(id) && (1...lastDay).contains(ordered) && due <= lastDay &&
        (1...4).contains(cases) && carrier.ships(food)
    }
}

struct GalleyLanding {
    var received = 0
    var rejected = 0
    var cost = 0
}

struct GalleyOrderBook: Codable, Equatable {
    private(set) var orders: [GalleyFreight] = []
    private(set) var nextTicket = 1

    func deliveries(on day: Int) -> [GalleyFreight] {
        orders.filter { $0.due == day }.sorted { $0.id < $1.id }
    }

    func committed(on day: Int) -> Int { deliveries(on: day).reduce(0) { $0 + $1.price } }

    func inbound(_ food: GalleyFood, through day: Int) -> Int {
        orders.filter { $0.food == food && $0.due <= day }.reduce(0) { $0 + $1.units }
    }

    func reserveForDelivery(on day: Int) -> Int { max(0, 140 - committed(on: day)) }

    func bookingIssue(food: GalleyFood, cases: Int, carrier: GalleyCarrier, day: Int, end: Int) -> String? {
        guard (1...4).contains(cases), carrier.ships(food) else { return "Choose a carrier for this cargo." }
        let arrival = carrier.due(after: day)
        guard arrival <= end else { return "This delivery would arrive after the passage ends." }
        guard orders.count < 18, nextTicket < 999 else { return "The order book is full." }
        guard carrier.quotation(for: food, cases: cases) <= reserveForDelivery(on: arrival) else {
            return "Day \(arrival) would exceed the $140 receiving allowance."
        }
        return nil
    }

    @discardableResult
    mutating func book(food: GalleyFood, cases: Int, carrier: GalleyCarrier, day: Int, end: Int) -> Bool {
        guard bookingIssue(food: food, cases: cases, carrier: carrier, day: day, end: end) == nil else { return false }
        orders.append(.init(id: nextTicket, food: food, carrier: carrier, ordered: day, cases: cases))
        nextTicket += 1
        return true
    }

    @discardableResult
    mutating func cancel(_ id: Int, orderedToday day: Int) -> Bool {
        guard let index = orders.firstIndex(where: { $0.id == id && $0.ordered == day }) else { return false }
        orders.remove(at: index)
        return true
    }

    mutating func unload(on day: Int, into pantry: inout GalleyPantry) -> GalleyLanding {
        var landing = GalleyLanding()
        for delivery in deliveries(on: day) {
            let accepted = pantry.receive(delivery.food, units: delivery.units, on: day)
            landing.received += accepted
            landing.rejected += delivery.units - accepted
            landing.cost += delivery.price
        }
        orders.removeAll { $0.due == day }
        return landing
    }

    func compareCarriers(food: GalleyFood, cases: Int, day: Int, end: Int) -> [GalleyCarrier] {
        GalleyCarrier.offers(food: food, day: day, end: end)
            .filter { bookingIssue(food: food, cases: cases, carrier: $0, day: day, end: end) == nil }
            .sorted { ($0.quotation(for: food, cases: cases), $0.due(after: day)) < ($1.quotation(for: food, cases: cases), $1.due(after: day)) }
    }

    func validOrders(from day: Int, through end: Int) -> Bool {
        guard orders.count <= 18, (1...999).contains(nextTicket), Set(orders.map(\.id)).count == orders.count,
              orders.allSatisfy({ $0.valid(through: end) && $0.id < nextTicket && $0.ordered <= day && $0.due >= day }) else { return false }
        return Set(orders.map(\.due)).allSatisfy { committed(on: $0) <= 140 }
    }
}
