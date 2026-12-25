import Foundation

enum RetailGoal: String, CaseIterable {
    case earnings = "Profit", coverage = "Availability", reach = "Members"

    func grade(_ row: MarketTally) -> Int {
        switch self {
        case .earnings: return row.profit()
        case .coverage: return row.satisfaction() * 5 + row.units - row.missed()
        case .reach: return (row.joined - row.lapsed) * 100 + row.units
        }
    }

    func preferable(_ a: MarketTally, to b: MarketTally) -> Bool {
        let lhs = grade(a), rhs = grade(b)
        if lhs != rhs { return lhs > rhs }
        if a.profit() != b.profit() { return a.profit() > b.profit() }
        return a.invoice.charge < b.invoice.charge
    }
}

struct MarketTrial: Identifiable {
    let name: String
    let plan: MarketPlan
    let tally: MarketTally
    var id: String { name }

    func changes(from current: MarketTally) -> String {
        let gain = tally.profit() - current.profit()
        let access = tally.satisfaction() - current.satisfaction()
        return "$\(gain) profit change · \(access) pt access change"
    }
}

struct RetailLab {
    let station: MarketStation
    let audience: MarketAudience
    let goal: RetailGoal

    func rate(_ name: String, changing edit: (inout MarketPlan) -> Void) -> MarketTrial {
        var option = station
        edit(&option.plan)
        return .init(name: name, plan: option.plan, tally: option.simulate(audience).tally)
    }

    func ranked(_ list: [MarketTrial]) -> [MarketTrial] {
        list.sorted { goal.preferable($0.tally, to: $1.tally) }
    }

    func campaigns() -> [MarketTrial] {
        var trials = [MarketTrial]()
        for campaign in MarketCampaign.allCases {
            let targeted = campaign == .window || campaign == .pair
            for item in targeted ? Merchandise.allCases : [station.plan.feature] {
                let name = targeted ? "\(campaign.rawValue) · \(item.rawValue)" : campaign.rawValue
                trials.append(rate(name) { $0.campaign = campaign; $0.feature = item })
            }
        }
        return ranked(trials)
    }

    func roster() -> [MarketTrial] {
        let limit = min(3, 1 + audience.call.hands / 2)
        return ranked(MarketShift.allCases.flatMap { shift in
            (1...limit).map { hands in
                rate("\(shift.rawValue) · \(hands) per counter") { $0.shift = shift; $0.clerks = hands }
            }
        })
    }

    func contracts() -> [MarketTrial] {
        ranked(RetailSupplier.allCases.map { supplier in
            rate(supplier.rawValue) { $0.supplier = supplier }
        })
    }

    func priceCurve(for item: Merchandise) -> [MarketTrial] {
        var display = station.plan.display(item)
        return ranked(display.allowedPrices().map { price in
            display.price = price
            return rate("$\(price)") { $0.update(display) }
        })
    }

    /// Build a window from empty shelves. Each slot goes to the SKU with the largest marginal score.
    func allocate() -> MarketTrial {
        var model = station
        for i in model.plan.displays.indices { model.plan.displays[i].slots = 1 }
        while model.plan.vacant > 0 {
            let round = RetailLab(station: model, audience: audience, goal: goal)
            let options = model.plan.displays.filter { $0.slots < 4 }.map { row in
                var larger = row
                larger.slots += 1
                return round.rate(row.item.rawValue) { $0.update(larger) }
            }
            guard let choice = round.ranked(options).first else { break }
            model.plan = choice.plan
        }
        return .init(name: "Window allocation", plan: model.plan, tally: model.simulate(audience).tally)
    }

    func demandToPier(buffer: Int) -> [Merchandise: Int] {
        var demand: [Merchandise: Int] = [:]
        var current = audience
        while true {
            for row in station.plan.displays {
                let expected = current.expected(row, plan: station.plan, club: station.club)
                demand[row.item, default: 0] += expected
            }
            guard current.call.day < current.call.last else { break }
            current = MarketAudience(current.call.advance(current.voyage), traffic: audience.traffic)
            if station.plan.supplier.serviceLimit(current.call) > 0 { break }
        }
        return demand.mapValues { min(30, ($0 * (100 + buffer) + 99) / 100) }
    }
}

extension MarketPlan {
    mutating func applyTargets(_ targets: [Merchandise: Int]) {
        for i in displays.indices {
            if let level = targets[displays[i].item] { displays[i].target = min(30, max(0, level)) }
        }
    }

    mutating func clearShelf(_ item: Merchandise) {
        guard let i = displays.firstIndex(where: { $0.item == item }) else { return }
        displays[i].slots = 0
        displays[i].target = 0
    }

    mutating func distributeEvenly() {
        let seats = 16 / max(1, displays.count)
        let spare = 16 - seats * displays.count
        for i in displays.indices { displays[i].slots = seats + (i < spare ? 1 : 0) }
    }
}

struct MarketProjection {
    let rows: [MarketDay]

    static func predict(_ voyage: WakeVoyage, station: MarketStation, traffic: RetailTraffic) -> Self {
        var shop = station, next = voyage
        var rows: [MarketDay] = []
        for _ in voyage.day...voyage.days {
            let audience = MarketAudience(next, traffic: traffic)
            let run = shop.simulate(audience)
            rows.append(run)
            shop.accept(run)
            next = audience.call.advance(next)
        }
        return Self(rows: rows)
    }

    func stockout(_ item: Merchandise) -> Int? {
        rows.first { row in row.tally.sales.contains { $0.item == item && $0.outOfStock > 0 } }?.tally.day
    }

    func lowCash() -> MarketDay? {
        rows.min { $0.stores.cash < $1.stores.cash }
    }

    func contributions() -> Int {
        rows.reduce(0) { $0 + $1.tally.stationQuote().cost }
    }
}
