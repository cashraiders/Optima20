import Foundation

struct GalleyLot: Codable, Equatable, Identifiable {
    let id: Int
    let food: GalleyFood
    let received: Int
    var useBy: Int
    var units: Int
    var zone: GalleyZone
    var previouslyFrozen: Bool

    func daysLeft(on day: Int) -> Int { useBy - day }

    func available(on day: Int) -> Bool {
        received <= day && daysLeft(on: day) >= 0 && units > 0 && zone != .frozen
    }

    func accepts(_ destination: GalleyZone, on day: Int) -> Bool {
        guard useBy >= day, destination != zone else { return false }
        if destination == .frozen { return zone == .cold && food.canFreeze && !previouslyFrozen }
        return zone == .frozen && destination == food.home
    }

    func isSound(at day: Int) -> Bool {
        (1...9999).contains(id) && (1...day).contains(received) && (received...received + 12).contains(useBy)
            && (1...145).contains(units) && (zone == food.home || (zone == .frozen && previouslyFrozen && food.canFreeze))
            && (!previouslyFrozen || food.canFreeze)
    }
}

struct GalleyPantry: Codable, Equatable {
    private(set) var lots: [GalleyLot] = []
    private(set) var nextID = 1

    static func stowOpeningStores(on day: Int) -> Self {
        var pantry = Self()
        let stocks: [(GalleyFood, Int)] = [(.rice,28),(.oats,22),(.beans,22),(.greens,24),(.fish,12),(.eggs,14),(.fruit,18),(.dairy,12)]
        for (food, units) in stocks { _ = pantry.receive(food, units: units, on: day) }
        return pantry
    }

    func inZone(_ zone: GalleyZone) -> [GalleyLot] {
        lots.filter { $0.zone == zone }.sorted { ($0.useBy, $0.id) < ($1.useBy, $1.id) }
    }

    func occupied(_ zone: GalleyZone) -> Int { lots.filter { $0.zone == zone }.reduce(0) { $0 + $1.units } }

    func remainingRoom(in zone: GalleyZone) -> Int { max(0, zone.capacity - occupied(zone)) }

    func inventory(on day: Int) -> [GalleyFood: Int] {
        lots.filter { $0.available(on: day) }.reduce(into: [:]) { $0[$1.food, default: 0] += $1.units }
    }

    func expiryList(through day: Int) -> [GalleyLot] {
        lots.filter { $0.useBy <= day }.sorted { ($0.useBy, $0.id) < ($1.useBy, $1.id) }
    }

    func expiringUnits(through day: Int) -> Int { expiryList(through: day).reduce(0) { $0 + $1.units } }

    func nextToOpen(_ food: GalleyFood, day: Int) -> [Int] {
        lots.filter { $0.food == food && $0.available(on: day) }
            .sorted { ($0.useBy, $0.id) < ($1.useBy, $1.id) }.map(\.id)
    }

    /// Dock deliveries may overfill a locker. The receipt returns only the amount actually landed.
    mutating func receive(_ food: GalleyFood, units: Int, on day: Int) -> Int {
        let amount = min(max(0, units), remainingRoom(in: food.home))
        guard amount > 0 else { return 0 }
        let expiry = day + food.shelfDays - 1
        if let match = lots.firstIndex(where: { $0.food == food && $0.zone == food.home && $0.received == day && $0.useBy == expiry && !$0.previouslyFrozen }) {
            lots[match].units += amount
        } else {
            guard lots.count < 90, nextID < 9999 else { return 0 }
            lots.append(.init(id: nextID, food: food, received: day, useBy: expiry, units: amount, zone: food.home, previouslyFrozen: false))
            nextID += 1
        }
        return amount
    }

    mutating func draw(_ food: GalleyFood, units: Int, on day: Int) -> Int {
        var left = max(0, units)
        for id in nextToOpen(food, day: day) where left > 0 {
            guard let index = lots.firstIndex(where: { $0.id == id }) else { continue }
            let take = min(left, lots[index].units)
            lots[index].units -= take
            left -= take
        }
        lots.removeAll { $0.units == 0 }
        return max(0, units) - left
    }

    mutating func issue(_ dish: GalleyDish, pans requested: Int, day: Int) -> Int {
        let pans = min(max(0, requested), dish.possiblePans(using: inventory(on: day)))
        for (food, count) in dish.units(for: pans) { _ = draw(food, units: count, on: day) }
        return pans
    }

    func moveLimit(for id: Int, to destination: GalleyZone, day: Int) -> Int {
        guard let lot = lots.first(where: { $0.id == id }), lot.accepts(destination, on: day) else { return 0 }
        let maximum = min(lot.units, remainingRoom(in: destination))
        if (lots.count >= 90 || nextID >= 9999) && maximum < lot.units { return 0 }
        return maximum
    }

    @discardableResult
    mutating func relocate(_ id: Int, units: Int, to destination: GalleyZone, day: Int) -> Bool {
        guard units > 0, units <= moveLimit(for: id, to: destination, day: day),
              let index = lots.firstIndex(where: { $0.id == id }) else { return false }
        let old = lots[index]
        let frozen = destination == .frozen
        let expiry = frozen ? min(old.received + 12, old.useBy + 4) : min(old.useBy, day + 1)
        if old.units == units {
            lots[index].zone = destination
            lots[index].useBy = expiry
            lots[index].previouslyFrozen = true
        } else {
            guard lots.count < 90, nextID < 9999 else { return false }
            lots[index].units -= units
            lots.append(.init(id: nextID, food: old.food, received: old.received, useBy: expiry, units: units,
                              zone: destination, previouslyFrozen: true))
            nextID += 1
        }
        return true
    }

    mutating func expire(after day: Int) -> Int {
        let waste = expiringUnits(through: day)
        lots.removeAll { $0.useBy <= day }
        return waste
    }

    mutating func discard(_ id: Int, units: Int) -> Int {
        guard let index = lots.firstIndex(where: { $0.id == id }) else { return 0 }
        let amount = min(lots[index].units, max(0, units))
        lots[index].units -= amount
        if lots[index].units == 0 { lots.remove(at: index) }
        return amount
    }

    func validateLots(at day: Int) -> Bool {
        guard lots.count <= 90, (1...9999).contains(nextID), Set(lots.map(\.id)).count == lots.count,
              lots.allSatisfy({ $0.isSound(at: day) && $0.id < nextID }) else { return false }
        return GalleyZone.allCases.allSatisfy { occupied($0) <= $0.capacity }
    }
}
