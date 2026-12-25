import Foundation

struct MarketTally: Codable, Equatable, Identifiable {
    let day: Int
    let final: Bool
    let invoice: MarketInvoice
    let sales: [RetailSale]
    let redeemed: Int
    let issued: Int
    let joined: Int
    let lapsed: Int
    let runningCost: Int
    let loss: Int
    let recovery: Int
    let wrapped: Int
    var id: Int { day }

    var units: Int { sales.reduce(0) { $0 + $1.sold } }
    var gross: Int { sales.reduce(0) { $0 + $1.turnover } }
    var netSales: Int { gross - redeemed }

    static func calculate(audience: MarketAudience, plan: MarketPlan, club: RetailClub,
                          delivery: MarketInvoice, queue: RetailQueue, stores: MarketStores) -> Self {
        let volume = queue.sales.reduce(0) { $0 + $1.sold }
        let missed = queue.sales.reduce(0) { $0 + $1.requested - $1.sold }
        let total = queue.sales.reduce(0) { $0 + $1.turnover }
        let joined = club.signups(sold: volume, guests: audience.guests, bonus: plan.joinBonus)
        let redeemed = club.use(on: total, plan: plan)
        let final = audience.call.day == audience.call.last
        let wrapped = plan.wrap ? queue.sales.filter(\.item.gift).reduce(0) { $0 + $1.sold } : 0
        let running = plan.overhead(guests: audience.guests) + wrapped
        let recovery = final ? buyback(stores) : 0
        return Self(day: audience.call.day, final: final, invoice: delivery, sales: queue.sales,
                    redeemed: redeemed, issued: final ? 0 : (total - redeemed) / 12 + (plan.joinBonus ? joined : 0),
                    joined: joined, lapsed: club.lapses(missed: missed), runningCost: running,
                    loss: final ? stores.capital() - stores.cash - recovery : 0,
                    recovery: recovery, wrapped: wrapped)
    }

    static func buyback(_ stock: MarketStores) -> Int {
        stock.accounts.reduce(0) { $0 + $1.value.closeout($1.key) }
    }

    func costOfGoods() -> Int {
        sales.reduce(0) { $0 + $1.basis }
    }

    func profit() -> Int {
        netSales - costOfGoods() - runningCost - loss - (invoice.charge - invoice.goods)
    }

    func missed() -> Int {
        sales.reduce(0) { $0 + $1.requested - $1.sold }
    }

    func satisfaction() -> Int {
        let base = units * 100 / max(1, units + missed())
        let markup = sales.reduce(0) { $0 + max(0, $1.price - $1.item.list) * $1.sold }
        let perk = min(10, (wrapped + redeemed) / 3)
        return min(100, max(0, base + perk - markup * 100 / max(1, gross)))
    }

    func stationQuote() -> StationOutcome {
        let rating = satisfaction()
        let mood: Int
        switch rating { case 95...: mood = 2; case 82...: mood = 1; case 65...: mood = 0; case 45...: mood = -1; default: mood = -2 }
        let cost = min(180, max(0, 42 - profit() / 4))
        return .init(cost: cost, mood: mood, summary: "\(units) sold · \(missed()) missed · $\(netSales) sales · $\(profit()) result.")
    }

    func replay(day expected: Int, guests: Int, stores: inout MarketStores, club: inout RetailClub) throws {
        guard day == expected, sales.map(\.item) == invoice.lots.map(\.item) else { throw WakeArchiveFault.invalid }
        try invoice.check(stores: stores)
        stores.postPurchase(invoice)
        for sale in sales { try sale.replay(on: &stores) }
        try club.verify(self, guests: guests)
        guard (0...units).contains(wrapped), (12...180).contains(runningCost),
              runningCost >= wrapped + 12,
              recovery == (final ? Self.buyback(stores) : 0),
              loss == (final ? stores.capital() - stores.cash - recovery : 0),
              !final || issued == 0 else { throw WakeArchiveFault.invalid }
        stores.settleSales(self)
        club.record(self)
    }
}

struct MarketDay {
    let tally: MarketTally
    let queue: RetailQueue
    let stores: MarketStores
    let club: RetailClub

    func headline() -> String {
        if tally.final { return "Final buyback $\(tally.recovery) · markdown loss $\(tally.loss)" }
        if stores.cash < 0 { return "Trading account overdrawn. Purchasing pauses until sales restore cash." }
        if let lost = tally.sales.max(by: { $0.lostSales() < $1.lostSales() }), lost.lostSales() > 0 {
            return lost.item.rawValue + " · " + lost.explanation()
        }
        return queue.unspentCapacity()
    }
}

struct MarketStation: StationProgram {
    let opened: Int
    var plan = MarketPlan()
    private(set) var stores: MarketStores
    private(set) var club = RetailClub()
    private(set) var log: [MarketTally] = []

    static func initial(_ voyage: WakeVoyage) -> Self {
        var station = Self(opened: voyage.day, stores: .opening(voyage.route))
        if voyage.route == .nordic { station.plan.feature = .fleece }
        return station
    }

    func validate(for voyage: WakeVoyage) throws {
        try plan.validate()
        let closed = voyage.isComplete ? voyage.days : voyage.day - 1
        guard (1...voyage.day).contains(opened), log.count == closed - opened + 1 else { throw WakeArchiveFault.invalid }
        var stock = MarketStores.opening(voyage.route)
        var program = RetailClub()
        let guests = HotelManifest().totalGuests(voyage)
        for (i, entry) in log.enumerated() {
            guard entry.final == (entry.day == voyage.days) else { throw WakeArchiveFault.invalid }
            try entry.replay(day: opened + i, guests: guests, stores: &stock, club: &program)
        }
        guard stores == stock, club == program else { throw WakeArchiveFault.invalid }
    }

    func simulate(_ audience: MarketAudience) -> MarketDay {
        let invoice = MarketInvoice.quote(plan: plan, stores: stores, call: audience.call)
        var inventory = stores
        inventory.postPurchase(invoice)
        var queue = RetailQueue(audience: audience, plan: plan)
        for row in plan.displays {
            let demand = audience.expected(row, plan: plan, club: club)
            queue.checkout(row, requested: demand, plan: plan, stores: &inventory)
        }
        let tally = MarketTally.calculate(audience: audience, plan: plan, club: club, delivery: invoice, queue: queue, stores: inventory)
        var after = club
        after.record(tally)
        inventory.settleSales(tally)
        return MarketDay(tally: tally, queue: queue, stores: inventory, club: after)
    }

    func outcome(for voyage: WakeVoyage) -> StationOutcome {
        guard !voyage.isComplete, opened + log.count == voyage.day else {
            return .init(cost: 0, mood: 0, summary: "Trading closed.")
        }
        return simulate(MarketAudience(voyage)).tally.stationQuote()
    }

    mutating func close(_ voyage: WakeVoyage) {
        guard !voyage.isComplete, opened + log.count == voyage.day else { return }
        accept(simulate(MarketAudience(voyage)))
    }

    mutating func accept(_ run: MarketDay) {
        guard run.tally.day == opened + log.count else { return }
        stores = run.stores
        club = run.club
        log.append(run.tally)
    }
}
