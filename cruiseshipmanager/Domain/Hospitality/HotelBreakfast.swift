import Foundation

enum HotelTray: String, CaseIterable, Codable, Identifiable {
    case continental = "Continental tray", hot = "Cooked breakfast", picnic = "Port picnic"
    var id: Self { self }

    var cartSpace: Int { self == .hot ? 2 : 1 }
    var allowance: Int { self == .hot ? 3 : 2 }
}

enum HotelDelivery: String, CaseIterable, Codable, Identifiable {
    case door = "Cabin door", lounge = "Deck collection"
    var id: Self { self }
}

struct HotelTrayOrder: Codable, Equatable, Identifiable {
    let party: HotelParty
    var style: HotelTray
    var delivery: HotelDelivery
    var quantity: Int
    var id: HotelParty { party }
}

struct HotelCartRun: Equatable {
    let delivered: [HotelParty: Int]
    let usedSpace: Int
    let usedMinutes: Int
    let expense: Int
    var total: Int { delivered.values.reduce(0, +) }
}

struct HotelBreakfast: Codable, Equatable {
    private(set) var standing: [HotelTrayOrder] = []

    func order(for party: HotelParty) -> HotelTrayOrder {
        standing.first { $0.party == party } ??
            HotelTrayOrder(party: party, style: party == .explorers ? .picnic : .continental, delivery: .door, quantity: 0)
    }

    func interested(_ party: HotelParty, voyage: WakeVoyage, manifest: HotelManifest) -> Int {
        let cabins = HotelCabin.allCases.reduce(0) { $0 + manifest.assigned(party, to: $1, voyage: voyage) }
        let port = voyage.day == 1 || voyage.day == voyage.days
        return min(12, cabins / 2 + (port && party == .explorers ? 3 : 1))
    }

    func loadSpace(_ voyage: WakeVoyage) -> Int {
        let service = voyage.allocation(for: .dining)
        return service.crew == 0 ? 0 : min(26, 5 + service.crew + service.budget / 140)
    }

    func runnerWindow(_ voyage: WakeVoyage) -> Int {
        let crew = voyage.allocation(for: .dining).crew
        return min(45, crew * 4)
    }

    func minutesPerTray(_ order: HotelTrayOrder) -> Int {
        if order.delivery == .lounge { return 1 }
        return order.style == .hot || order.party == .families ? 4 : 3
    }

    func loadingOrder() -> [HotelParty] {
        let enrolled = standing.map(\.party)
        return enrolled + HotelParty.allCases.filter { !enrolled.contains($0) }
    }

    mutating func write(_ item: HotelTrayOrder, voyage: WakeVoyage, manifest: HotelManifest) -> Bool {
        guard (0...interested(item.party, voyage: voyage, manifest: manifest)).contains(item.quantity),
              item != order(for: item.party) else { return false }
        if let position = standing.firstIndex(where: { $0.party == item.party }) {
            if item.quantity == 0 { standing.remove(at: position) } else { standing[position] = item }
        } else if item.quantity > 0 {
            standing.append(item)
        } else { return false }
        return true
    }

    mutating func advance(_ party: HotelParty) -> Bool {
        guard let index = standing.firstIndex(where: { $0.party == party }), index > 0 else { return false }
        standing.swapAt(index, index - 1)
        return true
    }

    func compatibleDemand(_ item: HotelTrayOrder, voyage: WakeVoyage, manifest: HotelManifest) -> Int {
        let bookings = interested(item.party, voyage: voyage, manifest: manifest)
        let port = voyage.day == 1 || voyage.day == voyage.days
        let bonus = (item.style == .picnic && port) || (item.style == .hot && !port)
        return min(bookings, max(1, bookings - (bonus ? 0 : 1)))
    }

    func dispatch(_ voyage: WakeVoyage, manifest: HotelManifest) -> HotelCartRun {
        let space = loadSpace(voyage), minutes = runnerWindow(voyage)
        var used = 0, time = 0, expense = 0
        var delivered: [HotelParty: Int] = [:]
        for item in standing {
            let count = min(item.quantity, compatibleDemand(item, voyage: voyage, manifest: manifest),
                            (space - used) / item.style.cartSpace, (minutes - time) / minutesPerTray(item))
            delivered[item.party] = count
            used += count * item.style.cartSpace
            time += count * minutesPerTray(item)
            expense += count * item.style.allowance
        }
        return HotelCartRun(delivered: delivered, usedSpace: used, usedMinutes: time, expense: expense)
    }

    func missedOrders(_ plan: HotelCartRun) -> Int {
        standing.reduce(0) { $0 + max(0, $1.quantity - (plan.delivered[$1.party] ?? 0)) }
    }

    func suggested(_ party: HotelParty, voyage: WakeVoyage, manifest: HotelManifest) -> HotelTrayOrder {
        var item = order(for: party)
        let port = voyage.day == 1 || voyage.day == voyage.days
        item.style = port && party == .explorers ? .picnic : (party == .couples ? .hot : .continental)
        item.delivery = party == .explorers ? .lounge : .door
        item.quantity = min(3, compatibleDemand(item, voyage: voyage, manifest: manifest))
        return item
    }

    func checkOrders() throws {
        guard standing.count <= HotelParty.allCases.count, Set(standing.map(\.party)).count == standing.count,
              standing.allSatisfy({ (1...12).contains($0.quantity) }) else { throw WakeArchiveFault.invalid }
    }
}
