import Foundation

/// Alternative responses and schedule choices share a starting snapshot. No decision is committed.
enum CharterPolicy: String, CaseIterable, Identifiable {
    case free = "Save cash", balanced = "Value", generous = "Goodwill"
    var id: Self { self }

    func rank(_ option: WakeResponse) -> Int {
        switch self {
        case .free: return -option.cost * 1000 + option.moodDelta
        case .balanced: return 60 * option.moodDelta - option.cost
        case .generous: return 100_000 * option.moodDelta - option.cost
        }
    }

    func choose(in incident: WakeIncident, cash: Int) -> WakeResponse? {
        let options = incident.options.filter { $0.cost <= cash }
        return options.max { rank($0) < rank($1) }
    }

    func resolve(_ voyage: inout WakeVoyage) -> WakeResponse? {
        guard let incident = voyage.pendingIncident, let answer = choose(in: incident, cash: voyage.cash) else { return nil }
        voyage.cash -= answer.cost
        voyage.mood = min(100, max(0, voyage.mood + answer.moodDelta))
        voyage.pendingIncident = nil
        return answer
    }
}

enum CharterCourse: String, CaseIterable, Identifiable {
    case calendar = "Current draft", demand = "Match demand", preserve = "Lean plan", alternate = "Lean sea days"
    var id: Self { self }

    func build(_ voyage: WakeVoyage, draft: SailingCharter) -> WatchCalendar {
        var calendar = draft.calendar
        switch self {
        case .calendar: break
        case .demand: calendar.fill(.every, with: .fitting, voyage: voyage)
        case .preserve: calendar.fill(.every, with: .conserve, voyage: voyage)
        case .alternate:
            calendar.fill(.call, with: .fitting, voyage: voyage)
            calendar.fill(.sea, with: .conserve, voyage: voyage)
        }
        return calendar
    }
}

struct CharterTrial: Identifiable {
    let course: CharterCourse
    let policy: CharterPolicy
    let calendar: WatchCalendar
    let result: CharterScore
    let start: Int
    let decisions: [Int:WakeResponse]
    var id: String { course.rawValue + policy.rawValue }

    static func run(voyage: WakeVoyage, charter: SailingCharter, course: CharterCourse, policy: CharterPolicy) -> Self {
        var ship = voyage
        var signed = charter
        let plan = course.build(voyage, draft: charter)
        signed.calendar = plan
        ship.charter = signed
        var decisions: [Int:WakeResponse] = [:]
        while !ship.isComplete && !Task.isCancelled {
            let response = policy.resolve(&ship)
            if let response { decisions[ship.day] = response }
            let fee = response?.cost ?? CharterWatch.responseCharge(ship, day: ship.day)
            ship.projectDay(ship.forecast, incident: fee)
            if !ship.isComplete {
                let next = WakeScenarioIndex.draw(for: ship)
                ship.pendingIncident = next
                ship.presentedIncidents.insert(next.id)
            }
        }
        return Self(course: course, policy: policy, calendar: plan, result: .init(ship.charter ?? signed),
                    start: voyage.day, decisions: decisions)
    }

    func remaining() -> [CharterGrade] {
        result.grades.filter { $0.id >= start }
    }

    func incidentBill() -> Int {
        decisions.values.reduce(0) { $0 + $1.cost }
    }

    func worstDay() -> CharterGrade? {
        remaining().min { $0.earned() < $1.earned() }
    }

    func missedDays(_ metric: CharterMetric) -> [Int] {
        remaining().filter { $0.flag(metric)?.passed == false }.map(\.id)
    }

    func balance() -> Int {
        result.grades.last?.watch.reserve ?? 0
    }

    func pointsPerDay() -> Int {
        let future = remaining()
        return future.reduce(0) { $0 + $1.earned() } / max(1, future.count)
    }

    func unfilled() -> Int {
        remaining().reduce(0) { $0 + $1.watch.unfunded }
    }

    func taskList() -> [String] {
        let gaps = result.terms.goals.compactMap { goal -> String? in
            let dates = missedDays(goal.metric)
            guard !dates.isEmpty else { return nil }
            return goal.metric.rawValue + " · " + dates.map { "D\($0)" }.joined(separator: ", ")
        }
        return gaps.isEmpty ? ["All remaining targets met in this trial."] : gaps
    }

    func advantage(over other: Self) -> String {
        let points = result.points() - other.result.points()
        let money = balance() - other.balance()
        let margin = points > 0 ? "+\(points)" : "\(points)"
        return "\(margin) pt · \(money < 0 ? "−" : "+")$\(abs(money)) at arrival"
    }

    func report(_ voyage: WakeVoyage) -> String {
        var text = ["Trial · \(course.rawValue) / \(policy.rawValue)", calendar.report(voyage),
                    result.pointReport(voyage: voyage.name)]
        for day in decisions.keys.sorted() {
            if let choice = decisions[day] { text.append("Day \(day) · \(choice.title) · $\(choice.cost)") }
        }
        return text.joined(separator: "\n")
    }
}

enum CoursePriority: String, CaseIterable {
    case score = "Points", cash = "Reserve", stability = "Shortfall"

    func before(_ a: CharterTrial, _ b: CharterTrial) -> Bool {
        switch self {
        case .score: return (a.result.points(), a.balance()) > (b.result.points(), b.balance())
        case .cash: return (a.balance(), a.result.points()) > (b.balance(), b.result.points())
        case .stability: return (a.unfilled(), -a.result.points()) < (b.unfilled(), -b.result.points())
        }
    }
}

struct CharterComparison: Equatable {
    let voyage: WakeVoyage
    let draft: SailingCharter
    let policy: CharterPolicy

    func candidates() -> [CharterTrial] {
        var plans: [WatchCalendar] = []
        var rows: [CharterTrial] = []
        for course in CharterCourse.allCases where !Task.isCancelled {
            let plan = course.build(voyage, draft: draft)
            if plans.contains(plan) { continue }
            plans.append(plan)
            rows.append(.run(voyage: voyage, charter: draft, course: course, policy: policy))
        }
        return rows
    }

    func policySpread() -> [CharterTrial] {
        CharterPolicy.allCases.compactMap { choice in
            guard !Task.isCancelled else { return nil }
            return .run(voyage: voyage, charter: draft, course: .calendar, policy: choice)
        }
    }
}

struct CharterDebrief {
    let grades: [CharterGrade]

    func filter(metric: CharterMetric?, failures: Bool) -> [CharterGrade] {
        guard failures else { return grades }
        if let metric { return grades.filter { $0.flag(metric)?.passed == false } }
        return grades.filter { !$0.perfect }
    }

    func spending(_ metric: CharterExpense) -> Int {
        grades.reduce(0) { $0 + metric.amount($1.watch) }
    }

    func share(_ category: CharterExpense) -> Int {
        let total = grades.reduce(0) { $0 + $1.watch.totalSpend() }
        return total == 0 ? 0 : spending(category) * 100 / total
    }

    func peakExpense(_ category: CharterExpense) -> CharterWatch? {
        let days = grades.map(\.watch).filter { category.amount($0) > 0 }
        return days.max { category.amount($0) < category.amount($1) }
    }

    func curve(_ metric: CharterMetric) -> [Int] {
        grades.compactMap { $0.flag(metric)?.actual }
    }

    func worstGap(_ metric: CharterMetric) -> CharterGrade? {
        let misses = filter(metric: metric, failures: true)
        return misses.max { ($0.flag(metric)?.gap() ?? 0) < ($1.flag(metric)?.gap() ?? 0) }
    }

    func trend(_ metric: CharterMetric) -> String {
        let series = curve(metric)
        guard series.count > 1, let first = series.first, let last = series.last else { return "One reading" }
        if first == last { return "Unchanged" }
        if metric == .specialty, min(first, last) < -5 { return first < last ? "Now funded" : "Funding lost" }
        let better = metric.lowerWins ? last < first : last > first
        return (better ? "Improved by " : "Declined by ") + metric.format(abs(last - first))
    }

    func meanCoverage(_ department: WakeDepartment) -> Int {
        let readings = grades.compactMap { $0.watch.coverage[department] }
        return readings.reduce(0,+) / max(1, readings.count)
    }

    func pressureDays(_ department: WakeDepartment) -> [Int] {
        grades.compactMap { ($0.watch.strain[department, default: 0] > 0) ? $0.id : nil }
    }

    func reliefPriority() -> [WakeDepartment] {
        let ratings = WakeDepartment.allCases.map { ($0, meanCoverage($0) - 5 * pressureDays($0).count) }
        return ratings.sorted { $0.1 < $1.1 }.map(\.0)
    }

    func streak(_ metric: CharterMetric) -> Int {
        grades.reversed().prefix { $0.flag(metric)?.passed == true }.count
    }

    func officeImpact(_ office: ShipOffice) -> (days: Int, net: Int) {
        let days = grades.compactMap { $0.watch.funded[office] }
        return (days.count, days.reduce(0,+))
    }

    func fundedOfficeRanking() -> [ShipOffice] {
        let scores = ShipOffice.allCases.map { ($0, officeImpact($0)) }.filter { $0.1.days > 0 }
        return scores.sorted { $0.1.net > $1.1.net }.map(\.0)
    }
}

enum CharterExpense: String, CaseIterable, Identifiable {
    case departments = "Departments", services = "Posted desks", incident = "Incidents"
    var id: Self { self }

    func amount(_ watch: CharterWatch) -> Int {
        switch self {
        case .departments: watch.departmentCost
        case .services: watch.serviceCost
        case .incident: watch.incident
        }
    }
}

