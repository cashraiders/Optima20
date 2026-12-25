import Foundation

enum FreightKind: String, Codable, Identifiable, CaseIterable {
    case flowers = "Cut flowers", ceramics = "Ceramics", mail = "Island mail"
    case pantry = "Chilled fruit", textiles = "Textiles", spares = "Boat fittings"
    var id: Self { self }

    var cold: Bool { self == .flowers || self == .pantry }
    var fragile: Bool { self == .flowers || self == .ceramics }
    var mass: Int {
        switch self {
        case .flowers, .mail: 2
        case .textiles: 3
        case .ceramics, .pantry: 4
        case .spares: 6
        }
    }

    func handling(_ pallets: Int) -> Int {
        if cold { return 7 + pallets * 3 }
        if fragile { return 6 + pallets * 5 }
        return 3 + pallets * (mass >= 5 ? 4 : 2)
    }

    func premium(_ route: WakeRoute) -> Int {
        switch (self, route) {
        case (.flowers, .riviera), (.textiles, .adriatic), (.ceramics, .aegean),
             (.spares, .nordic), (.pantry, .nordic): 5
        case (.mail, _): 2
        default: 0
        }
    }

    func risk(in shift: FreightShift, protection: FreightProtection) -> Int {
        if cold { return max(0, shift.heat - 14) / 3 + (protection.cooling ? 0 : 11) }
        if fragile { return max(0, shift.swell - 7) * (protection.padding ? 1 : 2) }
        return max(0, shift.swell - 14) / 3
    }

    func standards() -> String {
        switch self {
        case .mail: "Island service carries a punctuality bonus."
        case .spares: "Heavy pallets. Check the bay’s load limit."
        case .flowers: "Cold storage required. Sensitive to heat and late transfers."
        case .ceramics: "Padding protects fragile parcels on rough crossings."
        case .pantry: "Cold storage required. Boost cooling on warm days."
        case .textiles: "Compact bundles accepted by every bay."
        }
    }
}

/// A quote never changes in transit. Destination days identify different calls to the same port.
struct FreightContract: Codable, Equatable, Identifiable {
    let kind: FreightKind
    let pickup: Int
    let due: Int
    let pallets: Int
    let fee: Int
    let badge: Int
    var id: Int { pickup * 10 + (FreightKind.allCases.firstIndex(of: kind) ?? 0) }
    var weight: Int { pallets * kind.mass }

    func route(_ voyage: WakeVoyage) -> String {
        let start = TradeCall.place(pickup, on: voyage)
        let end = TradeCall.place(due, on: voyage)
        return "\(start) → \(end) · Day \(due)"
    }

    func duration(at day: Int) -> Int {
        max(0, due - max(pickup, day))
    }

    func reward(arriving day: Int) -> Int {
        let bonus = kind == .mail && day <= due ? pallets * 4 : 0
        let late = max(0, day - due)
        return max(0, fee + bonus - late * (kind.cold ? 12 : 7) * pallets)
    }

    func available(to reputation: Int) -> Bool {
        reputation >= badge
    }

    func coverageFee(insured: Bool) -> Int {
        insured ? max(2, (fee + 9) / 10) : 0
    }

    func claim(for quality: Int, insured: Bool) -> Int {
        let damage = max(0, 90 - quality) * fee / 80
        return insured ? min(10, damage) : damage
    }

    func daysLate(at day: Int) -> Int {
        max(0, day - due)
    }

    func earlyReturn(on day: Int) -> Int {
        max(10, fee / 3 + duration(at: day) * pallets)
    }
}

struct FreightExchange {
    let voyage: WakeVoyage
    let calls: [Int]

    init(_ voyage: WakeVoyage) {
        self.voyage = voyage
        calls = (1...voyage.days).filter { voyage.isPortCall(day: $0) }
    }

    func sailing(onOrAfter day: Int) -> Int? {
        calls.first { $0 >= day && $0 < voyage.days }
    }

    func destinations(from day: Int) -> [Int] {
        Array(calls.filter { $0 > day }.prefix(3))
    }

    func offers(on day: Int) -> [FreightContract] {
        guard calls.contains(day), day < voyage.days else { return [] }
        let stops = destinations(from: day)
        return FreightKind.allCases.enumerated().map { index, kind in
            let key = 1730 + index * 3
            let destination = HotelSequence.sample(voyage, day: day, stream: key, count: stops.count)
            let pallets = 1 + HotelSequence.sample(voyage, day: day, stream: key + 1, count: 3)
            let bonus = HotelSequence.sample(voyage, day: day, stream: key + 2, count: 9)
            let due = stops[destination]
            let value = rate(kind, day: day, due: due) + bonus
            let badge = index == 5 ? 68 : (index == 3 ? 55 : 0)
            return FreightContract(kind: kind, pickup: day, due: due, pallets: pallets,
                                   fee: value * pallets, badge: badge)
        }
    }

    private func rate(_ kind: FreightKind, day: Int, due: Int) -> Int {
        let risk = kind.cold ? 8 : (kind.fragile ? 5 : 0)
        let base = 13 + kind.mass + kind.premium(voyage.route)
        return base + risk + 5 * (due - day)
    }

    func lanes(from day: Int) -> [FreightLane] {
        let options = calls.filter { $0 >= day }.flatMap { offers(on: $0) }
        return Dictionary(grouping: options, by: \.due).map { FreightLane(due: $0.key, cargo: $0.value) }
            .sorted { $0.due < $1.due }
    }
}

struct FreightLane: Identifiable {
    let due: Int
    let cargo: [FreightContract]
    var id: Int { due }

    func potential(standing: Int) -> Int {
        cargo.filter { $0.available(to: standing) }.reduce(0) { $0 + $1.reward(arriving: due) }
    }

    func demand() -> Int {
        cargo.reduce(0) { $0 + $1.pallets }
    }

    func coldShare() -> Int {
        let refrigerated = cargo.filter(\.kind.cold).reduce(0) { $0 + $1.pallets }
        return refrigerated * 100 / max(1, demand())
    }

    func fastest() -> FreightContract? {
        cargo.min { ($0.due - $0.pickup, -$0.fee) < ($1.due - $1.pickup, -$1.fee) }
    }
}
