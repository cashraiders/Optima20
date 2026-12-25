import Foundation

/// A one-watch availability trial on copies of the plant. The baseline uses posted controls;
/// the recovery column dispatches other available sets and the buffer with the missing set held off.
struct PlantSetTrial: Identifiable {
    let unit: PlantMachine
    let baseline: PlantDayBalance
    let outage: PlantDayBalance
    let replacement: PlantDayBalance
    var id: PlantMachine { unit }

    func lostPower() -> Int {
        let baselineServed = baseline.grid.served.values.reduce(0, +)
        return max(0, baselineServed - outage.grid.served.values.reduce(0, +))
    }

    func recoveredPower() -> Int {
        let remaining = outage.grid.served.values.reduce(0, +)
        return max(0, replacement.grid.served.values.reduce(0, +) - remaining)
    }

    func coreServiceHolds() -> Bool {
        replacement.grid.shortfall(.essential) == 0 && replacement.grid.fraction(.galley) >= 0.8
    }
}

enum PlantReserveSurvey {
    static func replacementOrders(for unit: PlantMachine, from station: PlantStation, voyage: WakeVoyage) -> PlantStation {
        var alternate = station
        alternate.grid.shoreEnabled = true
        alternate.grid.batteryMode = .buffer
        alternate.grid.priority = .catering
        alternate.alignGeneration(voyage, reserveUnit: unit)
        return alternate
    }

    static func run(_ station: PlantStation, voyage: WakeVoyage) -> [PlantSetTrial] {
        let baseline = station.evaluate(voyage)
        return PlantGrid.sets.map { unit in
            var reduced = station
            reduced.grid.modes[unit] = .idle
            let revised = replacementOrders(for: unit, from: station, voyage: voyage)
            return PlantSetTrial(unit: unit, baseline: baseline, outage: reduced.evaluate(voyage), replacement: revised.evaluate(voyage))
        }.sorted { lhs, rhs in
            let a = lhs.lostPower(), b = rhs.lostPower()
            return a == b ? lhs.unit.rawValue < rhs.unit.rawValue : a > b
        }
    }

    static func redundancyVerdict(_ trials: [PlantSetTrial]) -> String {
        let exposed = trials.filter { !$0.coreServiceHolds() }.count
        switch exposed {
        case 0: return "Core services hold in every recovery case."
        case 1: return "One generator outage leaves core service exposed."
        default: return "\(exposed) generator outages leave core service exposed."
        }
    }
}
