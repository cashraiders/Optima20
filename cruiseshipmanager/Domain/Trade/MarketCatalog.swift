import Foundation

enum Merchandise: String, Codable, Identifiable, CaseIterable {
    case postcard = "Postcards", prints = "Art prints", model = "Model ships"
    case shades = "Sunglasses", fleece = "Fleeces", tote = "Beach totes"
    var id: Self { self }

    var list: Int {
        switch self {
        case .postcard: 4
        case .prints: 14
        case .model: 23
        case .shades: 17
        case .fleece: 28
        case .tote: 12
        }
    }

    var footprint: Int {
        switch self {
        case .postcard, .shades: 1
        case .prints, .tote: 2
        case .model, .fleece: 3
        }
    }

    var gift: Bool { self == .postcard || self == .prints || self == .model }

    func affinity(_ party: HotelParty) -> Int {
        switch (self, party) {
        case (.postcard, .explorers), (.model, .families), (.prints, .couples),
             (.shades, .leisure), (.fleece, .explorers), (.tote, .families): 18
        case (.postcard, _), (.tote, .leisure), (.prints, .explorers): 10
        default: 5
        }
    }

    func season(_ call: TradeCall) -> Int {
        let weather = call.air
        switch self {
        case .postcard: return call.port ? 125 : 80
        case .prints: return call.day == call.last ? 160 : 90
        case .model: return call.last - call.day < 2 ? 150 : 100
        case .shades: return max(40, 100 + (weather.warmth - 20) * 4 - weather.rain)
        case .fleece: return max(35, 100 + (18 - weather.warmth) * 6 + weather.wind)
        case .tote: return call.day == 1 ? 145 : max(60, 120 - weather.rain)
        }
    }

    func impulse(_ seed: WakeVoyage) -> Int {
        let key = 817 + (Self.allCases.firstIndex(of: self) ?? 0)
        return 81 + HotelSequence.sample(seed, day: seed.day, stream: key, count: 39)
    }

    func sensitivity(at price: Int) -> Int {
        let slope = gift ? 135 : 185
        return max(20, min(200, 100 + (list - price) * slope / list))
    }

    func openingStock(for route: WakeRoute) -> Int {
        if self == .postcard { return 18 }
        if self == .fleece { return route == .nordic ? 12 : 5 }
        if self == .shades { return route == .nordic ? 5 : 12 }
        return gift ? 9 : 8
    }
}

enum RetailSupplier: String, CaseIterable, Identifiable, Codable {
    case local = "Port co-op", volume = "Wholesale", express = "Quay runner"
    var id: Self { self }
    var pack: Int { self == .volume ? 6 : (self == .local ? 2 : 1) }
    var fee: Int { self == .express ? 16 : (self == .local ? 5 : 8) }

    func cost(_ item: Merchandise, standing: Int) -> Int {
        let rate: Int
        switch self {
        case .local: rate = item.gift ? 42 : 62
        case .volume: rate = 44
        case .express: rate = 72
        }
        let credit = standing >= 100 ? 8 : standing / 20
        return max(1, (item.list * (rate - credit) + 50) / 100)
    }

    func serviceLimit(_ call: TradeCall) -> Int {
        guard call.pier else { return 0 }
        switch self {
        case .volume: return call.minutes >= 120 ? 60 : 0
        case .express: return min(25, call.minutes / 2)
        case .local: return min(35, max(0, call.minutes - call.air.rain) / 4)
        }
    }

    func loyalty(after purchase: Int, previous: Int) -> Int {
        guard purchase > 0 else { return max(0, previous - 3) }
        return min(100, previous + min(35, 8 + purchase / 10))
    }
}

enum MarketCampaign: String, Codable, CaseIterable, Identifiable {
    case plain = "None", window = "Window launch", circular = "Cabin circular", pair = "Pair offer"
    var id: Self { self }

    func expenses(_ guests: Int) -> Int {
        switch self {
        case .plain: 0
        case .window: 18
        case .circular: 6 + guests / 7
        case .pair: 9
        }
    }

    func uplift(for item: Merchandise, headliner: Merchandise, members: Int) -> Int {
        switch self {
        case .plain: 100
        case .window: item == headliner ? 165 : 95
        case .circular: 116 + min(18, members / 5)
        case .pair: item == headliner ? 145 : (item.gift == headliner.gift ? 110 : 100)
        }
    }

    func rebate(item: Merchandise, feature: Merchandise, sales: Int, price: Int) -> Int {
        guard self == .pair && item == feature else { return 0 }
        return sales / 2 * (price / 2)
    }
}

enum MarketShift: String, Codable, CaseIterable, Identifiable {
    case morning = "Morning", evening = "Evening", full = "All day"
    var id: Self { self }

    func reach(_ call: TradeCall, gift: Bool) -> Int {
        if self == .full { return 105 }
        if self == .morning { return gift ? 56 : (call.port ? 88 : 77) }
        return gift ? 90 : (call.port ? 50 : 63)
    }

    func capacity(_ call: TradeCall, clerks: Int, wrapping: Bool) -> Int {
        let crew = min(clerks, 1 + call.hands / 2)
        return (self == .full ? 22 : 14) * crew - (wrapping ? crew * 3 : 0)
    }
}

struct MarketDisplay: Codable, Equatable, Identifiable {
    let item: Merchandise
    var price: Int
    var slots: Int
    var target: Int
    var id: Merchandise { item }

    static func standard(_ item: Merchandise) -> Self {
        Self(item: item, price: item.list, slots: item == .postcard ? 3 : 2, target: item == .postcard ? 20 : 10)
    }

    func allowedPrices() -> ClosedRange<Int> {
        max(2, item.list * 6 / 10)...(item.list * 14 / 10)
    }

    func visibility() -> Int {
        switch slots { case 0: 0; case 1: 72; case 2: 100; case 3: 122; default: 133 }
    }

    func valid() -> Bool {
        (0...4).contains(slots) && (0...30).contains(target) && allowedPrices().contains(price)
    }
}

struct MarketPlan: Codable, Equatable {
    var displays = Merchandise.allCases.map(MarketDisplay.standard)
    var supplier = RetailSupplier.local
    var budget = 220
    var campaign = MarketCampaign.plain
    var feature = Merchandise.model
    var shift = MarketShift.full
    var clerks = 2
    var wrap = false
    var joinBonus = false
    var redeem = true

    var vacant: Int { 16 - displays.reduce(0) { $0 + $1.slots } }

    func validate() throws {
        guard displays.count == Merchandise.allCases.count, Set(displays.map(\.item)) == Set(Merchandise.allCases),
              displays.allSatisfy({ $0.valid() }), vacant >= 0, (1...3).contains(clerks),
              (0...550).contains(budget), budget.isMultiple(of: 10) else { throw WakeArchiveFault.invalid }
    }

    func display(_ item: Merchandise) -> MarketDisplay {
        displays.first { $0.item == item } ?? .standard(item)
    }

    mutating func update(_ row: MarketDisplay) {
        guard let i = displays.firstIndex(where: { $0.item == row.item }),
              row.valid(), row.slots <= vacant + displays[i].slots else { return }
        displays[i] = row
    }

    mutating func leadWith(_ item: Merchandise) {
        guard let index = displays.firstIndex(where: { $0.item == item }) else { return }
        displays.insert(displays.remove(at: index), at: 0)
    }

    func overhead(guests: Int) -> Int {
        let payroll = (shift == .full ? 19 : 12) * clerks
        return payroll + campaign.expenses(guests) + (joinBonus ? 6 : 0)
    }

    func programNote() -> String {
        switch campaign {
        case .plain: "Only the standard loyalty program is active."
        case .window: "\(feature.rawValue) occupy the front window. Expect 65% more interest at the expense of other lines."
        case .circular: "Reach every cabin before opening. Member referrals increase traffic."
        case .pair: "Every second unit of \(feature.rawValue) sells at half off, rounded down to whole dollars of discount."
        }
    }
}
