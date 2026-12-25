import Foundation

enum WatchTemplate: String, Codable, CaseIterable, Identifiable {
    case fixed = "Today’s plan", saved = "Saved plan", fitting = "Match demand"
    case conserve = "Conserve", even = "Balanced", harbor = "Port team", offshore = "Sea team"
    var id: Self { self }

    func allocations(_ voyage: WakeVoyage, day: Int) -> [WakeDepartment: WakeAllocation]? {
        switch self {
        case .fixed: return voyage.allocations
        case .saved: return voyage.savedPlan
        case .fitting:
            var sample = voyage
            sample.day = day
            return sample.demandProfile.allocations
        case .conserve: return WakeServicePreset.economy.allocations
        case .even: return WakeServicePreset.balanced.allocations
        case .harbor: return WakeServicePreset.turnaround.allocations
        case .offshore: return WakeServicePreset.seaDay.allocations
        }
    }

    static func choices(_ voyage: WakeVoyage) -> [Self] {
        allCases.filter { $0 != .saved || voyage.savedPlan != nil }
    }
}

struct WatchOrder: Identifiable, Codable, Equatable {
    let day: Int
    var source: WatchTemplate
    var plan: [WakeDepartment:WakeAllocation]
    var pinned = false
    var revised = false
    var id: Int { day }

    func cost() -> Int {
        plan.values.reduce(0) { $0 + $1.budget }
    }

    func crew() -> Int {
        plan.values.reduce(0) { $0 + $1.crew }
    }

    func validate(terms: CharterTerms) throws {
        guard day > terms.start, day <= terms.arrival, WakeVoyage.validPlan(plan)
        else { throw WakeArchiveFault.invalid }
    }

    func adding(_ station: WakeDepartment, crew: Int, money: Int) -> Self? {
        guard var allocation = plan[station], !pinned, (-12...12).contains(crew), (-2_000...2_000).contains(money) else { return nil }
        allocation.crew += crew
        allocation.budget += money
        var result = self
        result.plan[station] = allocation
        result.revised = true
        return WakeVoyage.validPlan(result.plan) ? result : nil
    }

    func moving(from donor: WakeDepartment, to recipient: WakeDepartment, crew: Int, budget: Int) -> Self? {
        guard donor != recipient, crew >= 0, budget >= 0, crew + budget > 0 else { return nil }
        let reduced = adding(donor, crew: -crew, money: -budget)
        return reduced?.adding(recipient, crew: crew, money: budget)
    }

    func summary() -> String {
        let title = revised ? "Custom" : source.rawValue
        return "\(title) · \(crew()) crew · $\(cost())"
    }

    func lowestCoverage(in voyage: WakeVoyage) -> (WakeDepartment, Int) {
        var test = voyage
        test.day = day
        test.allocations = plan
        test.serviceStrain = nil
        test.cash = max(4_000, test.cash)
        let levels = WakeDepartment.allCases.map { ($0, Int((100 * test.coverage(for: $0)).rounded())) }
        return levels.min { $0.1 < $1.1 } ?? (.crew, 0)
    }
}

enum WatchSelection: String, CaseIterable, Identifiable {
    case every = "All remaining", sea = "Days at sea", call = "Ports only", alternating = "Every other day"
    var id: Self { self }

    func includes(_ day: Int, voyage: WakeVoyage) -> Bool {
        guard day > voyage.day && day <= voyage.days else { return false }
        switch self {
        case .every: return true
        case .sea: return !voyage.isPortCall(day: day)
        case .call: return voyage.isPortCall(day: day)
        case .alternating: return !(day - voyage.day).isMultiple(of: 2)
        }
    }
}

struct WatchCalendar: Codable, Equatable {
    private(set) var orders: [WatchOrder] = []

    func validate(_ terms: CharterTerms, voyage: WakeVoyage) throws {
        let dates = orders.map(\.day)
        guard dates.count <= terms.arrival, Set(dates).count == dates.count, dates == dates.sorted(),
              dates.allSatisfy({ $0 > voyage.day }) else { throw WakeArchiveFault.invalid }
        try orders.forEach { try $0.validate(terms: terms) }
    }

    func order(_ day: Int) -> WatchOrder? {
        orders.first { $0.day == day }
    }

    func makeOrder(_ source: WatchTemplate, _ day: Int, _ voyage: WakeVoyage) -> WatchOrder? {
        guard (voyage.day..<voyage.days).contains(day - 1), order(day)?.pinned != true,
              let plan = source.allocations(voyage, day: day) else { return nil }
        return WatchOrder(day: day, source: source, plan: plan)
    }

    mutating func set(_ order: WatchOrder) {
        if let position = orders.firstIndex(where: { $0.day == order.day }) {
            orders[position] = order
        } else {
            orders.append(order)
            orders.sort { $0.day < $1.day }
        }
    }

    mutating func drop(_ day: Int) {
        orders.removeAll { $0.day == day && !$0.pinned }
    }

    mutating func flipLock(_ day: Int) {
        if let index = orders.firstIndex(where: { $0.day == day }) {
            orders[index].pinned.toggle()
        }
    }

    mutating func fill(_ selection: WatchSelection, with source: WatchTemplate, voyage: WakeVoyage) {
        for day in voyage.day...voyage.days where selection.includes(day, voyage: voyage) {
            if let order = makeOrder(source, day, voyage) { set(order) }
        }
    }

    mutating func clear(_ selection: WatchSelection, voyage: WakeVoyage) {
        orders.removeAll { !$0.pinned && selection.includes($0.day, voyage: voyage) }
    }

    mutating func repeatPlan(_ day: Int, selection: WatchSelection, voyage: WakeVoyage) {
        guard let original = order(day) else { return }
        for destination in day...voyage.days where destination > day && selection.includes(destination, voyage: voyage) {
            guard order(destination)?.pinned != true else { continue }
            set(.init(day: destination, source: original.source, plan: original.plan, revised: original.revised))
        }
    }

    mutating func consume(day: Int) -> [WakeDepartment:WakeAllocation]? {
        guard orders.first?.day == day else { return nil }
        return orders.removeFirst().plan
    }

    func expenditure(_ voyage: WakeVoyage) -> Int {
        var cost = 0, daily = voyage.plannedSpend
        for day in voyage.day...voyage.days {
            if let order = order(day) { daily = order.cost() }
            cost += daily
        }
        return cost
    }

    func changeDays(from original: WatchCalendar, voyage: WakeVoyage) -> [Int] {
        (voyage.day...voyage.days).filter { order($0) != original.order($0) }
    }

    func inherited(day: Int, voyage: WakeVoyage) -> [WakeDepartment:WakeAllocation] {
        orders.last { $0.day < day }?.plan ?? voyage.allocations
    }

    func report(_ voyage: WakeVoyage) -> String {
        var lines = ["\(voyage.name) · Allocation orders", "Remaining department plan · $\(expenditure(voyage))"]
        for order in orders {
            lines.append("\nDay \(order.day) · \(order.summary())")
            for station in WakeDepartment.allCases {
                guard let row = order.plan[station] else { continue }
                lines.append("\(station.title) · \(row.crew) crew · $\(row.budget)")
            }
        }
        return lines.joined(separator: "\n")
    }
}

struct SailingCharter: Codable, Equatable {
    var terms: CharterTerms
    var calendar = WatchCalendar()
    private(set) var log: [CharterWatch] = []

    func validate(_ voyage: WakeVoyage) throws {
        try terms.validate(in: voyage)
        try calendar.validate(terms, voyage: voyage)
        let completed = voyage.isComplete ? voyage.days : voyage.day - 1
        guard completed - terms.start + 1 == log.count else { throw WakeArchiveFault.invalid }
        for (index, stamp) in log.enumerated() {
            try stamp.verify(in: voyage, terms: terms, day: terms.start + index)
        }
    }

    mutating func record(_ voyage: WakeVoyage, _ forecast: WakeWatchForecast, incident: Int) {
        guard !voyage.isComplete, voyage.day == terms.start + log.count else { return }
        log.append(CharterWatch(opening: voyage, forecast: forecast, flagship: terms.flagship, incident: incident))
    }

    func nextGrade(_ voyage: WakeVoyage) -> CharterGrade? {
        guard !voyage.isComplete else { return nil }
        let cost = CharterWatch.responseCharge(voyage, day: voyage.day)
        let current = CharterWatch(opening: voyage, forecast: voyage.forecast, flagship: terms.flagship, incident: cost)
        return current.grade(terms)
    }
}

