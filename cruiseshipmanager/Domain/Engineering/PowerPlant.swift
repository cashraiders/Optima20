import Foundation

enum PlantMachine: String, CaseIterable, Identifiable, Codable {
    case portSet = "Port generator", centerSet = "Centre generator", aftSet = "Aft generator"
    case freshMaker = "Water maker", chiller = "Climate plant", drive = "Propulsion drive"
    var id: Self { self }

    var generatorRating: Int? {
        switch self {
        case .portSet: 420
        case .centerSet: 330
        case .aftSet: 250
        default: nil
        }
    }
}

enum PlantCircuit: String, CaseIterable, Identifiable {
    case essential = "Core hotel", galley = "Galley", water = "Water maker", climate = "Climate", amenities = "Amenities"
    var id: Self { self }
}

enum PlantDispatch: String, CaseIterable, Identifiable, Codable {
    case idle = "Off", cruise = "Cruise", peak = "High output"
    var id: Self { self }
}

enum PlantPriority: String, CaseIterable, Identifiable, Codable {
    case comfort = "Cabin comfort", water = "Water reserves", catering = "Meal service"
    var id: Self { self }
    var order: [PlantCircuit] {
        switch self {
        case .comfort: [.essential, .climate, .galley, .water, .amenities]
        case .water: [.essential, .water, .climate, .galley, .amenities]
        case .catering: [.essential, .galley, .water, .climate, .amenities]
        }
    }
}

enum PlantBatteryMode: String, CaseIterable, Identifiable, Codable {
    case buffer = "Cover shortfall", conserve = "Retain charge", recharge = "Replenish"
    var id: Self { self }
}

struct PlantGrid: Codable, Equatable {
    static let sets: [PlantMachine] = [.portSet, .centerSet, .aftSet]
    var modes: [PlantMachine: PlantDispatch] = [.portSet: .cruise, .centerSet: .cruise, .aftSet: .idle]
    var priority = PlantPriority.comfort
    var batteryMode = PlantBatteryMode.buffer
    var shoreEnabled = true
    var batteryKWh = 1_800
    var bankReserve = 20

    func validate() throws {
        guard Set(modes.keys) == Set(Self.sets), (0...3_600).contains(batteryKWh),
              (0...80).contains(bankReserve), bankReserve.isMultiple(of: 5) else { throw WakeArchiveFault.invalid }
    }

    func availableKW(_ set: PlantMachine, bay: PlantWorkshop, offline: Set<PlantMachine>) -> Int {
        guard let rating = set.generatorRating, !offline.contains(set) else { return 0 }
        let fraction: Double
        switch modes[set] ?? .idle {
        case .idle: fraction = 0
        case .cruise: fraction = 0.74
        case .peak: fraction = 1
        }
        return Int(Double(rating) * fraction * bay.performance(of: set))
    }

    func availableShore(_ conditions: PlantConditions) -> Int {
        shoreEnabled && conditions.alongside ? 250 : 0
    }

    func dischargeLimit() -> Int {
        guard batteryMode == .buffer else { return 0 }
        return max(0, batteryKWh - 3_600 * bankReserve / 100) * 9 / (10 * 24)
    }

    func acceptanceLimit() -> Int {
        guard batteryMode == .recharge else { return 0 }
        return min(100, (3_600 - batteryKWh) * 10 / (9 * 24))
    }

    func stationCost(_ conditions: PlantConditions, shoreKW: Int) -> Int {
        Int((Double(shoreKW) * conditions.portQuote(base: 0.052, channel: 8)).rounded())
    }

    /// Base load, rotating sets and shoreside supply are represented by equivalent average power for the watch.
    func dispatch(load: [PlantCircuit: Int], conditions: PlantConditions, workshop: PlantWorkshop,
                  offline: Set<PlantMachine>, fuelLitres: Int) -> PlantGridReport {
        let demand = load.values.reduce(0, +)
        let requested = demand + acceptanceLimit()
        let shore = min(requested, availableShore(conditions))
        let targets = Self.sets.map { availableKW($0, bay: workshop, offline: offline) }
        let generatorKW = min(targets.reduce(0, +), max(0, requested - shore), fuelLitres / 6)
        var units: [PlantMachine: Int] = [:]
        var remainder = generatorKW
        // Lead sets load first; changing the lead/off modes changes running wear and standby capacity.
        for (unit, limit) in zip(Self.sets, targets) {
            let actual = min(limit, remainder)
            units[unit] = actual
            remainder -= actual
        }
        let battery = min(dischargeLimit(), max(0, demand - shore - generatorKW))
        let supply = shore + generatorKW + battery
        var left = supply
        var served: [PlantCircuit: Int] = [:]
        for circuit in priority.order {
            let servedKW = min(left, load[circuit] ?? 0)
            served[circuit] = servedKW
            left -= servedKW
        }
        let storedKWh = min(3_600 - batteryKWh, left * 24 * 9 / 10)
        let batteryEnd = batteryKWh + storedKWh - (battery * 24 * 10 + 8) / 9
        return PlantGridReport(demand: load, served: served, units: units, shoreKW: shore, batteryKW: battery,
                               storedKWh: storedKWh, batteryEnd: max(0, batteryEnd), fuelLitres: generatorKW * 6,
                               spareKW: max(0, targets.reduce(0, +) + availableShore(conditions) - demand))
    }

    mutating func balanceSets(target: Int, workshop: PlantWorkshop, offline: Set<PlantMachine>) {
        let ranked = Self.sets.sorted { first, second in
            let a = workshop.condition(first), b = workshop.condition(second)
            return a == b ? (first.generatorRating ?? 0) > (second.generatorRating ?? 0) : a > b
        }
        modes = Dictionary(uniqueKeysWithValues: Self.sets.map { ($0, .idle) })
        var remaining = max(0, target)
        for set in ranked where remaining > 0 && !offline.contains(set) {
            modes[set] = .cruise
            let cruise = availableKW(set, bay: workshop, offline: offline)
            if cruise < remaining { modes[set] = .peak }
            remaining -= availableKW(set, bay: workshop, offline: offline)
        }
    }


}

struct PlantGridReport {
    let demand: [PlantCircuit: Int]
    let served: [PlantCircuit: Int]
    let units: [PlantMachine: Int]
    let shoreKW: Int
    let batteryKW: Int
    let storedKWh: Int
    let batteryEnd: Int
    let fuelLitres: Int
    let spareKW: Int

    func shortfall(_ circuit: PlantCircuit) -> Int { max(0, (demand[circuit] ?? 0) - (served[circuit] ?? 0)) }

    func fraction(_ circuit: PlantCircuit) -> Double {
        let request = demand[circuit] ?? 0
        return request > 0 ? Double(served[circuit] ?? 0) / Double(request) : 1
    }

    func constrainedCircuits() -> [PlantCircuit] { PlantCircuit.allCases.filter { shortfall($0) > 0 } }

    func loadingPercent(_ set: PlantMachine) -> Int {
        guard let rating = set.generatorRating else { return 0 }
        return (units[set] ?? 0) * 100 / rating
    }

    func hotelEffect() -> Int {
        if fraction(.essential) < 0.80 { return -2 }
        if fraction(.galley) < 0.8 || fraction(.amenities) < 0.45 { return -1 }
        return 0
    }
}
