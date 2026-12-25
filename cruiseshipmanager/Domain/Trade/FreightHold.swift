import Foundation

enum FreightBay: String, Codable, Identifiable, CaseIterable {
    case chilled = "Chiller", forward = "Forward", aft = "Aft"
    var id: Self { self }
    var capacity: Int { self == .aft ? 7 : (self == .forward ? 5 : 4) }
    var limit: Int { self == .aft ? 28 : (self == .forward ? 18 : 16) }

    func handling(_ cargo: FreightContract) -> Int {
        let travel = self == .forward ? 1 : (self == .aft ? 4 : 6)
        return cargo.kind.handling(cargo.pallets) + travel
    }

    func daily(_ cargo: FreightContract) -> Int {
        let rate = self == .chilled ? 4 : (self == .aft ? 1 : 2)
        return rate * cargo.pallets
    }

    func qualify(_ item: FreightContract) -> String? {
        if item.kind.cold && self != .chilled { return "Cold storage required" }
        if item.weight > limit { return "Above weight limit" }
        return nil
    }
}

struct FreightProtection: Codable, Equatable {
    var padding = true
    var cooling = false
    var insurance = false

    func careFee(_ shipment: FreightContract) -> Int {
        let chilled = shipment.kind.cold && cooling ? 2 : 0
        let packing = shipment.kind.fragile && padding ? 1 : 0
        return shipment.pallets * (chilled + packing)
    }

    func liability(_ cargo: FreightContract, worst quality: Int) -> Int {
        cargo.claim(for: quality, insured: insurance) + cargo.coverageFee(insured: insurance)
    }
}

struct FreightLoad: Codable, Equatable, Identifiable {
    let contract: FreightContract
    let bay: FreightBay
    let insured: Bool
    var quality = 100
    var costs = 0
    var id: Int { contract.id }

    func urgency(_ day: Int) -> Int {
        let delay = contract.daysLate(at: day)
        return 20 * delay + (100 - quality) + (contract.kind.cold ? 12 : 0) + contract.fee / 10
    }

    func net(arriving day: Int) -> Int {
        contract.reward(arriving: day) - contract.claim(for: quality, insured: insured) - costs
    }

    func handlingTime(blockedBy pallets: Int) -> Int {
        bay.handling(contract) + pallets * 3
    }

    mutating func transit(_ shift: FreightShift, protection: FreightProtection) -> Int {
        let deterioration = contract.kind.risk(in: shift, protection: protection)
        quality = max(0, quality - deterioration)
        let cost = bay.daily(contract) + protection.careFee(contract)
        costs += cost
        return cost
    }

    func warning(on day: Int) -> String? {
        if contract.due < day { return "\(contract.daysLate(at: day)) days late. Next transfer needs a relay." }
        if quality < 70 { return "Damage claim likely. Review protection." }
        if contract.due == day { return "Offload at this call." }
        return nil
    }
}

/// Each bay is a stack. Later loading puts a pallet near the access hatch.
struct FreightHold: Codable, Equatable {
    var loads: [FreightLoad] = []

    func inBay(_ bay: FreightBay) -> [FreightLoad] {
        loads.filter { $0.bay == bay }
    }

    func free(_ bay: FreightBay) -> Int {
        bay.capacity - inBay(bay).reduce(0) { $0 + $1.contract.pallets }
    }

    func spareWeight(_ bay: FreightBay) -> Int {
        bay.limit - inBay(bay).reduce(0) { $0 + $1.contract.weight }
    }

    func used() -> Int {
        loads.reduce(0) { $0 + $1.contract.pallets }
    }

    func payload() -> Int {
        loads.reduce(0) { $0 + $1.contract.weight }
    }

    func obstruction(_ load: FreightLoad) -> Int {
        guard let index = loads.firstIndex(where: { $0.id == load.id }) else { return 0 }
        return loads.dropFirst(index + 1).filter { $0.bay == load.bay }.reduce(0) { $0 + $1.contract.pallets }
    }

    func clashes(_ item: FreightContract, bay: FreightBay) -> Int {
        inBay(bay).filter { $0.contract.due < item.due }.count * item.pallets
    }

    func refuse(_ item: FreightContract, bay: FreightBay) -> String? {
        if let constraint = bay.qualify(item) { return constraint }
        if free(bay) < item.pallets { return "Not enough positions" }
        if spareWeight(bay) < item.weight { return "Not enough load allowance" }
        if loads.contains(where: { $0.id == item.id }) { return "Already aboard" }
        return nil
    }

    func availableBays(_ item: FreightContract) -> [FreightBay] {
        FreightBay.allCases.filter { refuse(item, bay: $0) == nil }
    }

    func preferBay(_ item: FreightContract) -> FreightBay? {
        availableBays(item).min { x, y in
            let a = clashes(item, bay: x) * 5 + x.daily(item)
            let b = clashes(item, bay: y) * 5 + y.daily(item)
            return a == b ? x.handling(item) < y.handling(item) : a < b
        }
    }

    mutating func embark(_ contract: FreightContract, bay: FreightBay, insured: Bool) -> Int {
        let entry = contract.coverageFee(insured: insured) + contract.pallets * 2
        loads.append(.init(contract: contract, bay: bay, insured: insured, costs: entry))
        return entry
    }

    mutating func unload(_ id: Int) -> FreightLoad? {
        guard let index = loads.firstIndex(where: { $0.id == id }) else { return nil }
        return loads.remove(at: index)
    }

    mutating func settleTransit(_ shift: FreightShift, protection: FreightProtection) -> Int {
        var charge = 0
        for index in loads.indices { charge += loads[index].transit(shift, protection: protection) }
        return charge
    }

    func sortedByDue() -> [FreightLoad] {
        loads.sorted { ($0.contract.due, $0.id) < ($1.contract.due, $1.id) }
    }

    func bill(daysTo day: Int, care: FreightProtection) -> Int {
        loads.reduce(0) {
            let cost = $1.bay.daily($1.contract) + care.careFee($1.contract)
            return $0 + $1.contract.duration(at: day) * cost
        }
    }

    func blockedMinutes() -> Int {
        loads.reduce(0) { result, load in
            let paid = loads.drop { $0.id != load.id }.dropFirst().filter {
                $0.bay == load.bay && $0.contract.due > load.contract.due
            }
            return result + paid.reduce(0) { $0 + 3 * $1.contract.pallets }
        }
    }
}
