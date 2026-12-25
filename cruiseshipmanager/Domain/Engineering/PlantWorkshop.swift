import Foundation

enum PlantPart: String, CaseIterable, Identifiable, Codable {
    case filter = "Filter packs", seal = "Seal sets", relay = "Control spares"
    var id: Self { self }

    var rate: Int {
        switch self { case .filter: 4; case .seal: 7; case .relay: 9 }
    }
}

enum PlantWorkScope: String, Codable, Identifiable, CaseIterable {
    case inspect = "Service check", refit = "Replace assembly", overhaul = "Deep overhaul"
    var id: Self { self }
    var hours: Int {
        switch self { case .inspect: 4; case .refit: 12; case .overhaul: 24 }
    }

    func parts(for machine: PlantMachine) -> [PlantPart: Int] {
        let assembly: PlantPart = [.freshMaker, .drive].contains(machine) ? .seal : .relay
        switch self {
        case .inspect: return [.filter: 1]
        case .refit: return [assembly: 1, .filter: 1]
        case .overhaul: return [assembly: 2, .filter: 2]
        }
    }

    func restore(_ condition: Int) -> Int {
        switch self {
        case .inspect: min(94, max(condition, min(85, condition + 12)))
        case .refit: min(98, condition + 35)
        case .overhaul: 100
        }
    }
}

struct PlantOrder: Codable, Equatable, Identifiable {
    let machine: PlantMachine
    let scope: PlantWorkScope
    var due: Int
    var priority: Int
    var remaining: Int
    var id: PlantMachine { machine }
    var started: Bool { remaining < scope.hours }

    func progress() -> Double { Double(scope.hours - remaining) / Double(scope.hours) }
}

struct PlantWorkshop: Codable, Equatable {
    var health: [PlantMachine: Int]
    var jobs: [PlantOrder] = []
    var stock: [PlantPart: Int] = [.filter: 4, .seal: 3, .relay: 3]
    var requisition: [PlantPart: Int] = [:]
    var overtime = false
    var completed = 0

    static func commissioned(seed: UInt64) -> Self {
        let values = PlantMachine.allCases.enumerated().map { index, machine in
            (machine, 78 + Int(16 * PlantConditions.sample(seed: seed, day: 0, channel: UInt64(20 + index))))
        }
        return PlantWorkshop(health: Dictionary(uniqueKeysWithValues: values))
    }

    func validate(days: Int) throws {
        guard Set(health.keys) == Set(PlantMachine.allCases), health.values.allSatisfy({ (0...100).contains($0) }),
              jobs.count <= PlantMachine.allCases.count, Set(jobs.map(\.machine)).count == jobs.count,
              Set(stock.keys) == Set(PlantPart.allCases), stock.values.allSatisfy({ (0...12).contains($0) }),
              requisition.allSatisfy({ (1...3).contains($0.value) && (stock[$0.key] ?? 0) + $0.value <= 12 }),
              (0...84).contains(completed),
              jobs.allSatisfy({ (1...days).contains($0.due) && (1...3).contains($0.priority)
                  && (1...$0.scope.hours).contains($0.remaining) }) else { throw WakeArchiveFault.invalid }
    }

    func condition(_ unit: PlantMachine) -> Int { health[unit] ?? 0 }

    func performance(of unit: PlantMachine) -> Double {
        let health = condition(unit)
        if health < 18 { return 0 }
        return health >= 78 ? 1 : 0.43 + Double(health - 18) * 0.0095
    }

    func suggestedJob(for machine: PlantMachine) -> PlantWorkScope {
        switch condition(machine) {
        case 0..<38: .overhaul
        case 38..<70: .refit
        default: .inspect
        }
    }

    func missingParts(for job: PlantOrder) -> [PlantPart: Int] {
        guard !job.started else { return [:] }
        var deficits: [PlantPart: Int] = [:]
        for (part, quantity) in job.scope.parts(for: job.machine) {
            let needed = quantity - (stock[part] ?? 0)
            if needed > 0 { deficits[part] = needed }
        }
        return deficits
    }

    func queueOrder(machine: PlantMachine) -> PlantOrder? { jobs.first { $0.machine == machine } }

    @discardableResult
    mutating func schedule(_ machine: PlantMachine, scope: PlantWorkScope, due: Int, priority: Int, voyage: WakeVoyage) -> Bool {
        guard !voyage.isComplete, (voyage.day...voyage.days).contains(due), (1...3).contains(priority),
              queueOrder(machine: machine) == nil else { return false }
        jobs.append(PlantOrder(machine: machine, scope: scope, due: due, priority: priority, remaining: scope.hours))
        return true
    }

    @discardableResult
    mutating func revise(_ machine: PlantMachine, due: Int, priority: Int, voyage: WakeVoyage) -> Bool {
        guard let index = jobs.firstIndex(where: { $0.machine == machine }), !voyage.isComplete,
              (voyage.day...voyage.days).contains(due), (1...3).contains(priority) else { return false }
        jobs[index].due = due
        jobs[index].priority = priority
        return true
    }

    @discardableResult
    mutating func cancel(_ machine: PlantMachine) -> Bool {
        guard let i = jobs.firstIndex(where: { $0.machine == machine }), !jobs[i].started else { return false }
        jobs.remove(at: i)
        return true
    }

    func rankedOrders() -> [PlantOrder] {
        jobs.sorted {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            if $0.due != $1.due { return $0.due < $1.due }
            return $0.machine.rawValue < $1.machine.rawValue
        }
    }

    func labourBudget(_ conditions: PlantConditions) -> Int {
        conditions.technicians * (overtime ? 9 : 6)
    }

    func purchaseCost(at conditions: PlantConditions) -> Int {
        guard conditions.alongside else { return 0 }
        return requisition.reduce(0) { $0 + $1.key.rate * $1.value }
    }

    @discardableResult
    mutating func request(_ part: PlantPart, quantity: Int) -> Bool {
        guard (0...3).contains(quantity), quantity + (stock[part] ?? 0) <= 12 else { return false }
        requisition[part] = quantity == 0 ? nil : quantity
        return true
    }

    mutating func provisionQueue() {
        let demand = jobs.filter { !$0.started }.reduce(into: [PlantPart: Int]()) { inventory, job in
            for (part, count) in job.scope.parts(for: job.machine) { inventory[part, default: 0] += count }
        }
        for part in PlantPart.allCases {
            _ = request(part, quantity: min(3, max(0, (demand[part] ?? 0) - (stock[part] ?? 0))))
        }
    }

    mutating func receiveParts(at conditions: PlantConditions) {
        guard conditions.alongside else { return }
        for (part, count) in requisition { stock[part, default: 0] = min(12, (stock[part] ?? 0) + count) }
        requisition.removeAll()
    }

    /// Parts are issued only on the first labour allocation. The berth delivery arrives after this shift.
    func planShift(_ conditions: PlantConditions) -> PlantShift {
        var budget = labourBudget(conditions), free = stock
        var assigned: [PlantMachine: Int] = [:], held: [PlantMachine: String] = [:]
        for job in rankedOrders() {
            if job.due > conditions.day { held[job.machine] = "Scheduled for day " + String(job.due); continue }
            if budget == 0 { held[job.machine] = "Waiting for a technician"; continue }
            let required = job.started ? [:] : job.scope.parts(for: job.machine)
            guard required.allSatisfy({ (free[$0.key] ?? 0) >= $0.value }) else {
                held[job.machine] = "Waiting for parts"; continue
            }
            for (part, quantity) in required { free[part, default: 0] -= quantity }
            let hours = min(budget, job.remaining)
            assigned[job.machine] = hours
            budget -= hours
        }
        return PlantShift(hours: assigned, held: held, availableAfter: free, unassigned: budget)
    }

    mutating func finishShift(_ shift: PlantShift) {
        stock = shift.availableAfter
        var pending: [PlantOrder] = []
        for var job in jobs {
            job.remaining -= shift.hours[job.machine] ?? 0
            if job.remaining > 0 { pending.append(job); continue }
            health[job.machine] = max(condition(job.machine), job.scope.restore(condition(job.machine)))
            completed += 1
        }
        jobs = pending
    }

    mutating func recordWear(_ loads: [PlantMachine: Double], context: PlantConditions, offline: Set<PlantMachine>) {
        for (index, machine) in PlantMachine.allCases.enumerated() where !offline.contains(machine) {
            let load = min(1.3, max(0, loads[machine] ?? 0))
            guard load > 0 else { continue }
            let health = condition(machine)
            let chance = Double(100 - health) / 640 + max(0, load - 0.85) * 0.10
            let fault = PlantConditions.sample(seed: context.seed, day: context.day, channel: UInt64(40 + index)) < chance
            let wear = max(1, Int((load * load * 4).rounded())) + (fault ? 9 : 0)
            self.health[machine] = max(0, health - wear)
        }
    }

    func weakMachines() -> [PlantMachine] {
        PlantMachine.allCases.filter { condition($0) < 70 }.sorted { condition($0) < condition($1) }
    }
}

struct PlantShift {
    let hours: [PlantMachine: Int]
    let held: [PlantMachine: String]
    let availableAfter: [PlantPart: Int]
    let unassigned: Int
    var offline: Set<PlantMachine> { Set(hours.keys) }
    var worked: Int { hours.values.reduce(0, +) }

    func status(_ job: PlantOrder) -> String {
        if let hours = hours[job.machine] {
            return hours == job.remaining ? "Completes this watch" : String(hours) + " technician-hours assigned"
        }
        return held[job.machine] ?? "Queued"
    }

    func overtimeCharge(context: PlantConditions) -> Int {
        max(0, worked - context.technicians * 6) * 2
    }
}
