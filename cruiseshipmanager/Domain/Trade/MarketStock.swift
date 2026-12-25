import Foundation

/// Weighted average cost. Selling the last unit clears rounding residue from the account.
struct RetailBalance: Codable, Equatable {
    var units: Int
    var value: Int

    static func opening(_ item: Merchandise, on route: WakeRoute) -> Self {
        let count = item.openingStock(for: route)
        return Self(units: count, value: count * (item.list / 2))
    }

    mutating func receive(_ quantity: Int, at price: Int) {
        guard quantity > 0 else { return }
        units += quantity
        value += price * quantity
    }

    mutating func issue(_ quantity: Int) -> Int {
        let sold = min(units, max(0, quantity))
        let basis = sold * value / max(1, units)
        units -= sold
        value -= basis
        return basis
    }

    func closeout(_ item: Merchandise) -> Int {
        min(value, units * max(1, item.list / 3))
    }
}

struct MarketStores: Codable, Equatable {
    var cash = 720
    var accounts: [Merchandise: RetailBalance]
    var reputation: [RetailSupplier: Int] = [:]
    static let capacity = 192

    static func opening(_ route: WakeRoute) -> Self {
        let rows = Merchandise.allCases.map { ($0, RetailBalance.opening($0, on: route)) }
        return Self(accounts: Dictionary(uniqueKeysWithValues: rows))
    }

    func balance(_ item: Merchandise) -> RetailBalance {
        accounts[item] ?? .init(units: 0, value: 0)
    }

    func usage() -> Int {
        accounts.reduce(0) { $0 + $1.value.units * $1.key.footprint }
    }

    func capital() -> Int {
        accounts.values.reduce(cash) { $0 + $1.value }
    }

    mutating func postPurchase(_ invoice: MarketInvoice) {
        for lot in invoice.lots {
            accounts[lot.item]?.receive(lot.units, at: lot.rate)
        }
        let source = invoice.supplier
        reputation[source] = source.loyalty(after: invoice.goods, previous: reputation[source, default: 0])
        cash -= invoice.charge
    }

    mutating func settleSales(_ totals: MarketTally) {
        cash += totals.netSales - totals.runningCost + totals.recovery
        if totals.final {
            for item in Merchandise.allCases { accounts[item] = .init(units: 0, value: 0) }
        }
    }
}

struct MarketDelivery: Identifiable, Codable, Equatable {
    let item: Merchandise
    let requested: Int
    let rate: Int
    let units: Int
    var id: Merchandise { item }

    func unfilledValue() -> Int {
        rate * (requested - units)
    }

    func check(_ supplier: RetailSupplier, trust: Int, opening: RetailBalance) throws {
        guard (0...30).contains(requested), (0...requested).contains(units),
              requested + opening.units <= 30, units.isMultiple(of: supplier.pack),
              rate == supplier.cost(item, standing: trust) else { throw WakeArchiveFault.invalid }
    }
}

struct MarketInvoice: Codable, Equatable {
    let supplier: RetailSupplier
    let capacity: Int
    let allowance: Int
    var lots: [MarketDelivery] = []

    var goods: Int { lots.reduce(0) { $0 + $1.units * $1.rate } }
    var charge: Int { goods == 0 ? 0 : goods + supplier.fee }

    func volume() -> Int {
        lots.reduce(0) { $0 + $1.units }
    }

    func space() -> Int {
        lots.reduce(0) { $0 + $1.units * $1.item.footprint }
    }

    func shortage() -> Int {
        lots.reduce(0) { $0 + $1.unfilledValue() }
    }

    func constraint(_ stores: MarketStores) -> String {
        if shortage() == 0 { return goods > 0 ? "All target levels reached." : "Targets are already covered." }
        if capacity == 0 { return "No delivery access in this window." }
        if capacity - volume() < supplier.pack { return "Supplier capacity reached." }
        if stores.usage() + space() + supplier.pack > MarketStores.capacity { return "Insufficient hold space." }
        if lots.contains(where: { $0.requested > $0.units && $0.requested - $0.units >= supplier.pack }) {
            return "Allowance or shelf space limits a full pack."
        }
        return "Pack sizes leave some shelves below target."
    }

    mutating func request(_ display: MarketDisplay, from stores: MarketStores) {
        let item = display.item
        let needed = max(0, display.target - stores.balance(item).units)
        let rate = supplier.cost(item, standing: stores.reputation[supplier, default: 0])
        let affordable = max(0, allowance - goods - supplier.fee) / rate
        let fit = max(0, MarketStores.capacity - stores.usage() - space()) / item.footprint
        let limit = min(needed, affordable, fit, capacity - volume())
        lots.append(.init(item: item, requested: needed, rate: rate, units: limit / supplier.pack * supplier.pack))
    }

    static func quote(plan: MarketPlan, stores: MarketStores, call: TradeCall) -> Self {
        var invoice = Self(supplier: plan.supplier, capacity: plan.supplier.serviceLimit(call),
                           allowance: max(0, min(stores.cash, plan.budget)))
        for display in plan.displays { invoice.request(display, from: stores) }
        return invoice
    }

    func check(stores: MarketStores) throws {
        guard (0...60).contains(capacity), (0...550).contains(allowance),
              lots.count == Merchandise.allCases.count, Set(lots.map(\.item)) == Set(Merchandise.allCases)
        else { throw WakeArchiveFault.invalid }
        let standing = stores.reputation[supplier, default: 0]
        for lot in lots { try lot.check(supplier, trust: standing, opening: stores.balance(lot.item)) }
        guard volume() <= capacity, charge <= min(allowance, max(0, stores.cash)),
              space() + stores.usage() <= MarketStores.capacity else { throw WakeArchiveFault.invalid }
    }
}
