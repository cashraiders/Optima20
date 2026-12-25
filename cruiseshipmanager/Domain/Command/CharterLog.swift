import Foundation

struct CharterWatch: Codable, Equatable, Identifiable {
    let day: Int
    let reserve, mood, incident, departmentCost, serviceCost, unfunded: Int
    let coverage, strain: [WakeDepartment:Int]
    let funded: [ShipOffice:Int]
    let flagshipEffect: Int?
    var id: Int { day }

    init(opening: WakeVoyage, forecast: WakeWatchForecast, flagship: ShipOffice, incident: Int) {
        day = opening.day
        reserve = forecast.reserveAfterClose
        mood = forecast.moodAfterClose
        self.incident = incident
        let desks = forecast.offices
        departmentCost = desks.service
        serviceCost = desks.extra
        unfunded = desks.shortfall + opening.plannedSpend - desks.service
        let paid = desks.lines.filter { $0.paid == $0.quote.cost }
        funded = Dictionary(uniqueKeysWithValues: paid.map { ($0.id, $0.effect) })
        flagshipEffect = funded[flagship]
        let levels = WakeDepartment.allCases.map { ($0, Int((opening.coverage(for: $0) * 100).rounded())) }
        coverage = Dictionary(uniqueKeysWithValues: levels)
        var handover = opening
        handover.recordServiceCarryover()
        strain = handover.serviceStrain ?? [:]
    }

    func verify(in voyage: WakeVoyage, terms: CharterTerms, day expected: Int) throws {
        guard day == expected, (0...56_000).contains(reserve), (0...100).contains(mood),
              (0...56_000).contains(incident), (0...4_000).contains(departmentCost),
              (0...ShipOffice.allCases.count * 180).contains(serviceCost),
              (0...(4_000 + ShipOffice.allCases.count * 180)).contains(unfunded),
              coverage.count == WakeDepartment.allCases.count, coverage.values.allSatisfy({ (0...100).contains($0) }),
              strain.count == WakeDepartment.allCases.count, strain.values.allSatisfy({ (0...3).contains($0) }),
              let watch = voyage.history.first(where: { $0.day == day && $0.kind == .watch }),
              departmentCost + serviceCost == -watch.cashDelta,
              incident == Self.responseCharge(voyage, day: day)
        else { throw WakeArchiveFault.invalid }
        let entries = voyage.history.filter { $0.day <= day }
        let receipts = voyage.dispatchLog?.first { $0.day == day }
        let full = receipts?.lines.filter { $0.paid == $0.quote.cost } ?? []
        guard reserve == voyage.days * 4_000 + entries.reduce(0, { $0 + $1.cashDelta }),
              mood == 82 + entries.reduce(0, { $0 + $1.moodDelta }),
              serviceCost == (receipts?.extra ?? 0), unfunded >= (receipts?.shortfall ?? 0),
              funded.count == full.count, full.allSatisfy({ funded[$0.id] == $0.effect }),
              flagshipEffect == funded[terms.flagship]
        else { throw WakeArchiveFault.invalid }
    }

    static func responseCharge(_ voyage: WakeVoyage, day: Int) -> Int {
        let line = voyage.history.first { $0.day == day && $0.kind == .incident }
        return -(line?.cashDelta ?? 0)
    }

    func weakest() -> WakeDepartment {
        WakeDepartment.allCases.min { coverage[$0, default: 0] < coverage[$1, default: 0] } ?? .crew
    }

    func mostStrained() -> WakeDepartment {
        WakeDepartment.allCases.max { strain[$0, default: 0] < strain[$1, default: 0] } ?? .crew
    }

    func average() -> Int {
        coverage.values.reduce(0,+) / max(1, coverage.count)
    }

    func totalStrain() -> Int {
        strain.values.reduce(0,+)
    }

    func totalSpend() -> Int {
        departmentCost + serviceCost + incident
    }

    func grade(_ terms: CharterTerms) -> CharterGrade {
        let results = terms.goals.map { $0.grade(self, terms: terms) }
        return CharterGrade(watch: self, flags: results)
    }

    func missingDivisions() -> [DeskDivision] {
        let visited = Set(funded.keys.map(\.division))
        return DeskDivision.allCases.filter { !visited.contains($0) }
    }
}

struct CharterResult: Identifiable {
    let metric: CharterMetric
    let target, actual: Int
    let passed: Bool
    let weight: Int
    var id: CharterMetric { metric }

    func gap() -> Int {
        guard !passed else { return 0 }
        return abs(target - actual)
    }

    func reading() -> String {
        let targetText = (metric.lowerWins ? "≤ " : "≥ ") + metric.format(target)
        return "\(metric.format(actual))  /  \(targetText)"
    }
}

struct CharterGrade: Identifiable {
    let watch: CharterWatch
    let flags: [CharterResult]
    var id: Int { watch.day }
    var perfect: Bool { flags.allSatisfy(\.passed) }

    func earned() -> Int {
        flags.filter(\.passed).reduce(0) { $0 + $1.weight }
    }

    func percentage() -> Int {
        100 * earned() / max(1, flags.reduce(0) { $0 + $1.weight })
    }

    func missed() -> [CharterResult] {
        flags.filter { !$0.passed }.sorted { $0.weight > $1.weight }
    }

    func flag(_ metric: CharterMetric) -> CharterResult? {
        flags.first { $0.metric == metric }
    }

    func priorities(terms: CharterTerms) -> [String] {
        let actions = missed().map { $0.metric.suggestion(watch, flagship: terms.flagship) }
        return watch.unfunded > 0 ? ["Cover a $\(watch.unfunded) shortfall before adding orders."] + actions : actions
    }

    func summary() -> String {
        let lead = "Day \(id) · \(percentage())% · $\(watch.reserve) remaining"
        let results = flags.map { ($0.passed ? "✓ " : "× ") + $0.metric.rawValue + " " + $0.reading() }
        return ([lead] + results).joined(separator: "\n")
    }
}

struct CharterScore {
    let terms: CharterTerms
    let grades: [CharterGrade]

    init(_ charter: SailingCharter) {
        terms = charter.terms
        grades = charter.log.map { $0.grade(charter.terms) }
    }

    func possiblePoints() -> Int {
        terms.totalWeight() * (terms.arrival - terms.start + 1)
    }

    func points() -> Int {
        grades.reduce(0) { $0 + $1.earned() }
    }

    func average() -> Int {
        points() * 100 / max(1, grades.count * terms.totalWeight())
    }

    func gradeRange() -> ClosedRange<Int> {
        let possible = max(1, possiblePoints())
        let remaining = max(0, possible - grades.count * terms.totalWeight())
        return (points() * 100 / possible)...((points() + remaining) * 100 / possible)
    }

    func standing() -> String {
        if grades.isEmpty { return "Awaiting the first close" }
        return CharterMedal.allCases.last(where: { average() >= $0.rawValue })?.title ?? "Building a record"
    }

    func target(_ medal: CharterMedal) -> Int {
        max(0, (possiblePoints() * medal.rawValue + 99) / 100 - points())
    }

    func outlook(_ medal: CharterMedal) -> String {
        let need = target(medal)
        if need == 0 { return "Secured" }
        if medal.rawValue > gradeRange().upperBound { return "Out of reach" }
        let days = terms.arrival - terms.start + 1 - grades.count
        return "\(need) pt left · average \((need + days - 1) / max(1, days)) per day"
    }

    func longestRun() -> Int {
        var current = 0, best = 0
        for day in grades {
            current = day.perfect ? current + 1 : 0
            best = max(best, current)
        }
        return best
    }

    func successes(_ metric: CharterMetric) -> Int {
        grades.filter { $0.flag(metric)?.passed == true }.count
    }

    func lostPoints(_ metric: CharterMetric) -> Int {
        grades.compactMap { $0.flag(metric) }.filter { !$0.passed }.reduce(0) { $0 + $1.weight }
    }

    func mostExpensiveMiss() -> CharterMetric? {
        let losses = terms.goals.map { ($0.metric, lostPoints($0.metric)) }.filter { $0.1 > 0 }
        return losses.max { $0.1 < $1.1 }?.0
    }

    func firstShortfall() -> Int? {
        grades.first { $0.watch.unfunded > 0 }?.id
    }

    func totalOutlay() -> Int {
        grades.reduce(0) { $0 + $1.watch.totalSpend() }
    }

    func pointReport(voyage: String) -> String {
        var report = [voyage + " · " + terms.name, terms.brief(),
                      "\(points()) of \(possiblePoints()) points · \(standing())",
                      "Best perfect streak · \(longestRun())"]
        report.append(contentsOf: grades.map { $0.summary() })
        return report.joined(separator: "\n\n")
    }
}

enum CharterMedal: Int, CaseIterable, Identifiable {
    case bronze = 55, silver = 75, gold = 90
    var id: Self { self }
    var title: String {
        switch self { case .bronze: "Bronze"; case .silver: "Silver"; case .gold: "Gold" }
    }
}

