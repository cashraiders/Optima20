import Foundation

enum RetailTraffic: String, CaseIterable {
    case light = "Quiet", normal = "Expected", busy = "Crowded"
    var weight: Int { self == .light ? 75 : (self == .busy ? 130 : 100) }
}

struct MarketAudience {
    let voyage: WakeVoyage
    let call: TradeCall
    let parties: [HotelParty: Int]
    let guests: Int
    let traffic: RetailTraffic

    init(_ voyage: WakeVoyage, traffic: RetailTraffic = .normal) {
        self.voyage = voyage
        self.call = TradeCall(voyage)
        self.traffic = traffic
        let cabins = voyage.hotel?.manifest ?? HotelManifest()
        parties = Dictionary(uniqueKeysWithValues: HotelParty.allCases.map { ($0, cabins.passengers(in: $0, voyage: voyage)) })
        guests = cabins.totalGuests(voyage)
    }

    func share(_ party: HotelParty, buying item: Merchandise) -> Int {
        let interest = parties[party, default: 0] * item.affinity(party)
        return (interest + 50) / 100
    }

    func strongest(_ item: Merchandise) -> HotelParty? {
        HotelParty.allCases.max { share($0, buying: item) < share($1, buying: item) }
    }

    func initialInterest(_ item: Merchandise) -> Int {
        let potential = HotelParty.allCases.reduce(0) { $0 + share($1, buying: item) }
        let base = potential * item.season(call) * item.impulse(voyage)
        return max(1, (base * traffic.weight + 500_000) / 1_000_000)
    }

    func expected(_ display: MarketDisplay, plan: MarketPlan, club: RetailClub) -> Int {
        let item = display.item
        let outreach = plan.campaign.uplift(for: item, headliner: plan.feature, members: club.members)
        let awareness = plan.shift.reach(call, gift: item.gift) * display.visibility()
        let goodwill = 48 + voyage.mood / 2 + club.members * 30 / max(1, guests)
        let sensitivity = item.sensitivity(at: display.price)
        let interest = initialInterest(item) * awareness * outreach * goodwill * sensitivity
        return min(guests, (interest + 5_000_000_000) / 10_000_000_000)
    }

    func lineCapacity(_ plan: MarketPlan, gifts: Bool) -> Int {
        plan.shift.capacity(call, clerks: plan.clerks, wrapping: gifts && plan.wrap)
    }
}

/// Member vouchers are earned on the previous day's paid purchases. They never create cash.
struct RetailClub: Codable, Equatable {
    var members = 6
    var vouchers = 0

    func use(on sales: Int, plan: MarketPlan) -> Int {
        guard plan.redeem else { return 0 }
        return min(vouchers, sales / 8, members * 2)
    }

    func signups(sold: Int, guests: Int, bonus: Bool) -> Int {
        min(max(0, guests - members), sold / (bonus ? 4 : 9))
    }

    func lapses(missed: Int) -> Int {
        min(members, missed / 6)
    }

    mutating func record(_ tally: MarketTally) {
        members += tally.joined - tally.lapsed
        vouchers = tally.final ? 0 : vouchers - tally.redeemed + tally.issued
    }

    func verify(_ tally: MarketTally, guests: Int) throws {
        guard (0...min(tally.gross / 8, members * 2, vouchers)).contains(tally.redeemed),
              tally.lapsed == lapses(missed: tally.missed()),
              (0...signups(sold: tally.units, guests: guests, bonus: true)).contains(tally.joined),
              (0...max(0, tally.gross / 12 + tally.joined)).contains(tally.issued)
        else { throw WakeArchiveFault.invalid }
    }
}

struct RetailSale: Codable, Equatable, Identifiable {
    let item: Merchandise
    let price: Int
    let requested: Int
    let stocked: Int
    let sold: Int
    let basis: Int
    let rebate: Int
    var id: Merchandise { item }

    var turnover: Int { sold * price - rebate }
    var outOfStock: Int { max(0, requested - stocked) }
    var queued: Int { min(stocked, requested) - sold }

    func unitMargin() -> Int {
        sold == 0 ? 0 : (turnover - basis) / sold
    }

    func lostSales() -> Int {
        price * (requested - sold)
    }

    func explanation() -> String {
        if requested == 0 { return "No demand at this price and display size." }
        if queued > 0 { return "Checkout could not serve \(queued). Add clerks or promote this line to the front." }
        if outOfStock > 0 { return "\(outOfStock) stockouts. Raise the target or find a smaller supplier pack." }
        return "All requests filled. \(stocked - sold) units remain."
    }

    func replay(on stores: inout MarketStores) throws {
        guard (0...250).contains(requested), (0...30).contains(stocked),
              (0...min(requested, stocked)).contains(sold),
              MarketDisplay.standard(item).allowedPrices().contains(price),
              (0...sold / 2 * (price / 2)).contains(rebate),
              stocked == stores.balance(item).units,
              basis == stores.accounts[item]?.issue(sold) else { throw WakeArchiveFault.invalid }
    }
}

struct RetailQueue {
    var gift: Int
    var general: Int
    var sales: [RetailSale] = []

    init(audience: MarketAudience, plan: MarketPlan) {
        gift = audience.lineCapacity(plan, gifts: true)
        general = audience.lineCapacity(plan, gifts: false)
    }

    mutating func checkout(_ row: MarketDisplay, requested: Int, plan: MarketPlan, stores: inout MarketStores) {
        let item = row.item
        let stocked = stores.balance(item).units
        let sold = min(stocked, requested, item.gift ? gift : general)
        if item.gift { gift -= sold } else { general -= sold }
        let discount = plan.campaign.rebate(item: item, feature: plan.feature, sales: sold, price: row.price)
        let cost = stores.accounts[item]?.issue(sold) ?? 0
        sales.append(.init(item: item, price: row.price, requested: requested, stocked: stocked,
                           sold: sold, basis: cost, rebate: discount))
    }

    func unspentCapacity() -> String {
        if gift == 0 && general == 0 { return "Both counters are full." }
        return "\(gift) spare gift transactions and \(general) spare travel transactions."
    }
}
