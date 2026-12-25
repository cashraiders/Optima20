import Foundation

struct EcoAudit {
    let rows: [EcoRecord]
    let standard: EcoStandard

    func wasteRate() -> Int {
        let processed = rows.reduce(0) { $0 + $1.recovered() + $1.transferLoss() }
        return rows.reduce(0) { $0 + $1.transferLoss() } * 100 / max(1, processed)
    }

    func diverted() -> Int {
        let produced = rows.flatMap(\.flows).reduce(0) { $0 + $1.produced }
        return rows.reduce(0) { $0 + $1.recovered() } * 100 / max(1, produced)
    }

    func prevented() -> Int {
        let bins = rows.flatMap(\.flows)
        let input = bins.reduce(0) { $0 + $1.source }
        return bins.reduce(0) { $0 + $1.avoided } * 100 / max(1, input)
    }

    func closingGap() -> Int {
        rows.reduce(0) { $0 + standard.cap(passengers: $1.guests) - $1.carbon.net }
    }

    func remainingAllowance(days: Int, passengers: Int) -> Int {
        guard days > 0 else { return 0 }
        return max(0, closingGap() + standard.cap(passengers: passengers) * days) / days
    }

    func intensity() -> Int {
        let total = rows.reduce(0) { $0 + $1.carbon.net }
        let heads = rows.reduce(0) { $0 + $1.guests }
        return total * 100 / max(1, heads)
    }

    func longestRun() -> Int {
        var current = 0, longest = 0
        for row in rows {
            current = standard.qualifies(row) ? current + 1 : 0
            longest = max(longest, current)
        }
        return longest
    }

    func overflowDays() -> [Int] {
        rows.filter { $0.volume() > EcoRecord.storage }.map(\.day)
    }

    func gaps() -> [String] {
        guard !rows.isEmpty else { return ["Close the first watch to start an audit."] }
        var items: [String] = []
        if rows.count < 2 { items.append("Complete two watches with this desk.") }
        if diverted() < standard.goal.divert { items.append("Divert \(standard.goal.divert - diverted()) more percentage points of total output.") }
        if prevented() < standard.goal.prevent { items.append("Prevent \(standard.goal.prevent - prevented()) more percentage points at source.") }
        if closingGap() < 0 { items.append("Recover \(-closingGap()) carbon points.") }
        if !overflowDays().isEmpty { items.append("Overflow occurred. This passage cannot earn a seal.") }
        return items
    }

    func seal() -> EcoStandard? {
        EcoStandard.allCases.reversed().first { level in EcoAudit(rows: rows, standard: level).gaps().isEmpty }
    }

    func projectStats(_ project: EcoBuild) -> (batches: Int, mass: Int) {
        let selected = rows.filter { $0.project == project }
        return (selected.reduce(0) { $0 + $1.batches }, selected.flatMap(\.flows).reduce(0) { $0 + $1.remade })
    }

    func worstDay() -> EcoRecord? {
        rows.min { standard.cap(passengers: $0.guests) - $0.carbon.net < standard.cap(passengers: $1.guests) - $1.carbon.net }
    }

    func balance(_ key: EcoStream) -> (made: Int, removed: Int, stock: Int) {
        let flows = rows.flatMap(\.flows).filter { $0.stream == key }
        let supply = flows.reduce(0) { $0 + $1.produced + $1.blended }
        let released = flows.reduce(0) { $0 + $1.loaded + $1.remade + $1.rejects }
        return (supply, released, flows.last?.end ?? 0)
    }

    func dominantLoss() -> EcoStream? {
        let totals = Dictionary(grouping: rows.flatMap(\.flows), by: \.stream).mapValues { list in
            list.reduce(0) { $0 + $1.loaded - $1.recycled }
        }
        return EcoStream.allCases.filter { totals[$0, default: 0] > 0 }.max { totals[$0, default: 0] < totals[$1, default: 0] }
    }

    func firstReliefDay() -> Int? {
        guard let full = rows.first(where: { $0.volume() > EcoRecord.storage }) else { return nil }
        return rows.first { $0.day > full.day && $0.volume() <= EcoRecord.storage }?.day
    }

    func recoveryWindow() -> String {
        guard let first = overflowDays().first else { return "The current orders keep all material inside the hold." }
        if let day = firstReliefDay() { return "Day \(first) exceeds the hold limit. Capacity recovers on day \(day)." }
        return "The hold stays above capacity from day \(first). Try a pier pickup or a different contractor."
    }
}

enum EcoGoal: String, CaseIterable {
    case space = "Capacity", low = "Emissions", frugal = "Cost", workshop = "Recovery"

    func penalty(_ row: EcoRecord) -> Int {
        let overflow = max(0, row.volume() - EcoRecord.storage)
        switch self {
        case .space: return row.volume() * 10 + row.charge
        case .low: return overflow + row.carbon.net * 2 + row.charge
        case .frugal: return overflow * 10 + row.charge * 10 - row.passengerEffect()
        case .workshop: return overflow + row.charge - row.recovered() * 3
        }
    }

    func prefers(_ left: EcoRecord, to right: EcoRecord) -> Bool {
        (penalty(left), left.charge, left.carbon.net, left.volume()) < (penalty(right), right.charge, right.carbon.net, right.volume())
    }
}

struct EcoTrial: Identifiable {
    let order: EcoOrder
    let record: EcoRecord
    let id: String

    func improvements(_ baseline: EcoRecord) -> String {
        let cost = record.charge - baseline.charge
        let carbon = record.carbon.net - baseline.carbon.net
        let volume = record.volume() - baseline.volume()
        return "Change · \(cost >= 0 ? "+" : "")\(cost) USD · \(carbon >= 0 ? "+" : "")\(carbon) points · \(volume >= 0 ? "+" : "")\(volume) L"
    }

    func dominates(_ other: Self) -> Bool {
        let a = record, b = other.record
        guard a.charge <= b.charge, a.volume() <= b.volume(), a.carbon.net <= b.carbon.net, a.recovered() >= b.recovered() else { return false }
        return a.charge < b.charge || a.volume() < b.volume() || a.carbon.net < b.carbon.net || a.recovered() > b.recovered()
    }
}

struct EcoLab {
    let order: EcoOrder
    let facts: EcoInputs
    let previous: EcoRecord?

    func vendors() -> [EcoTrial] {
        EcoVendor.allCases.flatMap { vendor in
            (1...4).map { count in
                var candidate = order
                candidate.freight.vendor = vendor
                candidate.freight.trucks = count
                candidate.freight.pickup = .automatic
                let result = candidate.commission(facts, previous: previous).record
                return EcoTrial(order: candidate, record: result, id: "\(vendor.rawValue) · \(count) truck\(count == 1 ? "" : "s")")
            }
        }
    }

    func lineTrials() -> [EcoTrial] {
        EcoSortRule.allCases.flatMap { mode in
            (0...4).map { shifts in
                var candidate = order
                candidate.line.shifts = shifts
                candidate.line.rule = mode
                let result = candidate.commission(facts, previous: previous).record
                return EcoTrial(order: candidate, record: result, id: "\(mode.rawValue) · \(shifts) extra shifts")
            }
        }
    }

    func refillTrials() -> [EcoTrial] {
        [false, true].flatMap { collect in
            stride(from: 0, through: 1600, by: 400).map { count in
                var candidate = order
                candidate.reuse.collect = collect
                candidate.reuse.issue = count
                let result = candidate.commission(facts, previous: previous).record
                return EcoTrial(order: candidate, record: result, id: "\(count) bottles · \(collect ? "Pickup" : "Self return")")
            }
        }
    }

    func efficient(_ options: [EcoTrial], goal: EcoGoal) -> [EcoTrial] {
        options.filter { item in !options.contains { $0.dominates(item) } }.sorted { goal.prefers($0.record, to: $1.record) }
    }

    func bestProject(for goal: EcoGoal) -> EcoOrder {
        var best = order
        var leader = best.commission(facts, previous: previous).record
        for project in EcoBuild.allCases {
            for target in 1...4 {
                var choice = order
                choice.line.project = project
                choice.line.target = target
                choice.line.reserve = min(150, (project.minutes * target + 14) / 15 * 15)
                let row = choice.commission(facts, previous: previous).record
                if goal.prefers(row, to: leader) {
                    best = choice
                    leader = row
                }
            }
        }
        return best
    }
}
