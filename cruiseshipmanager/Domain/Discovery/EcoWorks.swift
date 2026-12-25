import Foundation

enum EcoSortRule: String, Codable, CaseIterable {
    case easy = "Fastest", volume = "Space", carbon = "Carbon", manual = "Manual"

    func priority(_ flow: EcoFlow) -> Int {
        let mass = flow.produced
        let minutes = max(1, flow.stream.handlingTime(mass))
        switch self {
        case .easy: return mass * 100 / minutes
        case .volume: return flow.stream.volume(mass, baled: false)
        case .carbon: return flow.stream.avoidedEmissions(mass) * 100 / minutes
        case .manual: return 0
        }
    }
}

enum EcoBuild: String, Codable, CaseIterable, Identifiable {
    case grow = "Garden beds", art = "Mosaic wall", supply = "Return bins", display = "Exhibit stands"
    var id: Self { self }

    var recipe: [EcoStream:Int] {
        switch self {
        case .grow: [.organics: 28, .fibre: 5]
        case .art: [.glass: 12, .packaging: 3]
        case .supply: [.packaging: 15, .fibre: 2]
        case .display: [.fibre: 20, .packaging: 4]
        }
    }

    var minutes: Int {
        switch self {
        case .grow: 26
        case .art: 38
        case .supply: 19
        case .display: 30
        }
    }

    func available(_ flows: [EcoFlow]) -> Int {
        recipe.map { material, quantity in
            (flows.first { $0.stream == material }?.end ?? 0) / quantity
        }.min() ?? 0
    }

    func batches(_ flows: [EcoFlow], labor: Int, limit: Int) -> Int {
        min(max(0, labor) / minutes, available(flows), max(0, limit))
    }

    func shortages(_ flows: [EcoFlow], demand: Int) -> [String] {
        EcoStream.allCases.compactMap { key in
            guard let need = recipe[key] else { return nil }
            let stock = flows.first { $0.stream == key }?.end ?? 0
            return need * demand > stock ? "\(need * demand - stock) kg \(key.rawValue.lowercased())" : nil
        }
    }

    func credit(batches: Int) -> Int {
        switch self {
        case .grow: return batches * 35
        case .art: return batches * 9
        case .supply: return batches * 30
        case .display: return batches * 17
        }
    }

    func score(_ batches: Int, completed: Set<Self>) -> Int {
        guard batches > 0 else { return 0 }
        return credit(batches: batches) + (completed.contains(self) ? 0 : 45)
    }
}

struct EcoLine: Codable, Equatable {
    var shifts = 2
    var reserve = 45
    var rule = EcoSortRule.volume
    var manual = EcoStream.allCases.filter { $0 != .residual }
    var compress = true
    var project = EcoBuild.grow
    var target = 1

    func validate() throws {
        guard (0...4).contains(shifts), (0...150).contains(reserve), reserve.isMultiple(of: 15),
              manual.count == 4, Set(manual) == Set(EcoStream.allCases.filter { $0 != .residual }),
              (0...5).contains(target) else { throw WakeArchiveFault.invalid }
    }

    func capacity(_ facts: EcoInputs) -> Int {
        let available = 60 + min(6, facts.handlers) * 18 + shifts * 65
        return available - (compress && facts.utilityHeadroom() >= 50 ? 18 : 0)
    }

    func sortingOrder(_ bins: [EcoFlow]) -> [EcoStream] {
        if rule == .manual { return manual }
        return bins.filter { $0.stream != .residual }.sorted { rule.priority($0) > rule.priority($1) }.map(\.stream)
    }

    mutating func promote(_ key: EcoStream, bins: [EcoFlow]) {
        guard key != .residual else { return }
        manual = [key] + sortingOrder(bins).filter { $0 != key }
        rule = .manual
    }

    func accepted(_ stream: EcoStream, mass: Int, minutes: Int, facts: EcoInputs) -> Int {
        let batch = max(1, stream.handlingTime(5))
        let sorted = min(mass, minutes / batch * 5)
        return sorted * (100 - facts.spillRisk(for: stream)) / 100
    }

    func expense(_ work: EcoWork) -> Int {
        7 * shifts + (work.baled ? 8 : 0) + work.batches * 3
    }

    func requiredShifts(_ bins: [EcoFlow], facts: EcoInputs) -> Int? {
        let sort = bins.reduce(0) { $0 + $1.stream.handlingTime($1.produced) }
        let needed = sort + max(reserve, project.minutes * target)
        return (0...4).first { capacity(facts) + ($0 - shifts) * 65 >= needed }
    }
}

struct EcoWork {
    var bins: [EcoFlow]
    var sorting = 0
    var batches = 0
    let minutes: Int
    let baled: Bool

    init(_ plan: EcoOrder, facts: EcoInputs, bottles: EcoBottleRun, previous: EcoRecord?) {
        minutes = plan.line.capacity(facts)
        baled = plan.line.compress && facts.utilityHeadroom() >= 50
        bins = EcoStream.allCases.map { stream in
            let mass = stream.baseline(facts)
            let saved = plan.reuse.avoided(stream, facts: facts, run: bottles)
            let carried = previous?.flows.first { $0.stream == stream }?.end ?? 0
            return EcoFlow(stream: stream, start: carried, source: mass, avoided: min(mass, saved))
        }
    }

    mutating func sort(_ plan: EcoLine, facts: EcoInputs) {
        let ceiling = max(0, minutes - plan.reserve)
        var residual = 0
        for key in plan.sortingOrder(bins) {
            guard let index = bins.firstIndex(where: { $0.stream == key }) else { continue }
            let kilos = bins[index].produced
            let accepted = plan.accepted(key, mass: kilos, minutes: ceiling - sorting, facts: facts)
            bins[index].rejects = kilos - accepted
            sorting += min(ceiling - sorting, key.handlingTime(kilos))
            residual += kilos - accepted
        }
        if let mixed = bins.firstIndex(where: { $0.stream == .residual }) { bins[mixed].blended = residual }
    }

    mutating func make(_ plan: EcoLine) {
        batches = plan.project.batches(bins, labor: minutes - sorting, limit: plan.target)
        for i in bins.indices {
            bins[i].remade = (plan.project.recipe[bins[i].stream] ?? 0) * batches
        }
    }

    func recommendProject(previous: Set<EcoBuild>) -> EcoBuild? {
        let free = minutes - sorting
        let possible = EcoBuild.allCases.filter { $0.batches(bins, labor: free, limit: 1) == 1 }
        return possible.max { lhs, rhs in
            lhs.score(lhs.batches(bins, labor: free, limit: 5), completed: previous) <
                rhs.score(rhs.batches(bins, labor: free, limit: 5), completed: previous)
        }
    }

    /// Reserved time only limits the sorting line.
    /// A workshop can borrow any remaining sorting minutes.
    /// Minutes reserved for a batch that lacks material
    /// remain idle at the end of the watch.
    func idle(_ project: EcoBuild) -> Int {
        minutes - sorting - batches * project.minutes
    }
}

enum EcoVendor: String, CaseIterable, Codable {
    case standard = "Local", circular = "Circular", express = "Express"
    func dockRate(rain: Int) -> Int {
        let pace = self == .express ? 17 : (self == .circular ? 9 : 12)
        return rain > 55 ? pace - 3 : pace
    }

    func weighFee(_ mass: Int) -> Int {
        guard mass > 0 else { return 0 }
        switch self {
        case .standard: return 5 + (mass + 44) / 45
        case .circular: return 9 + (mass + 29) / 30
        case .express: return 24 + (mass + 34) / 35
        }
    }
}

enum EcoPickup: String, CaseIterable, Codable {
    case automatic = "Any pier", hold = "Hold", selected = "Booked days"
}

struct EcoFreight: Codable, Equatable {
    var vendor = EcoVendor.standard
    var pickup = EcoPickup.automatic
    var dates: Set<Int> = []
    var trucks = 2
    var priority = EcoStream.residual
    var retain = 0

    func verify(_ voyage: WakeVoyage) throws {
        guard (1...4).contains(trucks), (0...100).contains(retain), retain.isMultiple(of: 10),
              dates.count <= voyage.days, dates.allSatisfy({ (1...voyage.days).contains($0) && voyage.isPortCall(day: $0) })
        else { throw WakeArchiveFault.invalid }
    }

    func booked(day: Int) -> Bool {
        pickup == .automatic || (pickup == .selected && dates.contains(day))
    }

    mutating func toggle(_ day: Int, voyage: WakeVoyage) {
        guard day >= voyage.day, day <= voyage.days, voyage.isPortCall(day: day) else { return }
        if pickup == .automatic {
            dates = Set((voyage.day...voyage.days).filter { voyage.isPortCall(day: $0) })
        } else if pickup == .hold { dates = [] }
        pickup = .selected
        if !dates.insert(day).inserted { dates.remove(day) }
    }

    func dispatchOrder(_ bins: [EcoFlow], baled: Bool) -> [EcoStream] {
        let rest = bins.filter { $0.stream != priority }.sorted {
            $0.stream.volume($0.end, baled: baled) > $1.stream.volume($1.end, baled: baled)
        }
        return [priority] + rest.map(\.stream)
    }

    func releasable(_ bin: EcoFlow, finalDay: Bool) -> Int {
        if finalDay || bin.stream == .residual { return bin.end }
        return max(0, bin.end - retain)
    }
}

struct EcoLanding {
    let vendor: EcoVendor
    let window: Int, capacity: Int, zone: Int, rain: Int, trucks: Int
    let notice: String?
    var loaded = 0

    init(_ plan: EcoFreight, facts: EcoInputs) {
        vendor = plan.vendor
        trucks = plan.trucks
        zone = facts.port.portIndex
        rain = facts.air.rain
        window = facts.shoreWindow()
        if !facts.port.alongside { notice = "At sea. The hold carries forward." }
        else if facts.approach.berth == .launch { notice = "Tender berth. Goods need a pier." }
        else if !plan.booked(day: facts.port.day) { notice = "No pickup booked today." }
        else if window <= 30 { notice = "The berth window is too short to clear the truck." }
        else { notice = nil }
        capacity = notice == nil ? min(trucks * 600, max(0, window - 30) * vendor.dockRate(rain: rain)) : 0
    }

    mutating func discharge(_ work: inout EcoWork, plan: EcoFreight, finalDay: Bool) {
        for key in plan.dispatchOrder(work.bins, baled: work.baled) {
            guard loaded < capacity, let i = work.bins.firstIndex(where: { $0.stream == key }) else { continue }
            let amount = min(plan.releasable(work.bins[i], finalDay: finalDay), capacity - loaded)
            work.bins[i].loaded = amount
            work.bins[i].recycled = amount * key.recovery(self) / 100
            loaded += amount
        }
    }

    func expense() -> Int {
        guard capacity > 0 else { return 0 }
        return trucks * 4 + vendor.weighFee(loaded)
    }

    func advice() -> String {
        if let notice { return notice }
        if capacity == loaded && capacity < trucks * 600 { return "Berth time limits loading. Compare express service." }
        if loaded < (trucks - 1) * 600 { return "A truck can be released without affecting loading." }
        if capacity == loaded { return "At contract capacity. Review retained stock before adding a truck." }
        return "\(capacity - loaded) kg spare capacity today."
    }
}
