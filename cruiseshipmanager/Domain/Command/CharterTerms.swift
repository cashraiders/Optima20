import Foundation

enum CharterMetric: String, Codable, CaseIterable, Identifiable {
    case sentiment = "Guest mood", savings = "Reserve", quality = "Average coverage"
    case floor = "Weakest department", resilience = "Low strain", response = "Incident limit"
    case services = "Funded desks", variety = "Divisions", specialty = "Flagship desk"
    var id: Self { self }

    var symbol: String {
        switch self {
        case .sentiment: "face.smiling"
        case .savings: "banknote"
        case .quality: "gauge.with.dots.needle.67percent"
        case .floor: "arrow.up.to.line"
        case .resilience: "figure.roll"
        case .response: "flag"
        case .services: "checklist"
        case .variety: "square.grid.2x2"
        case .specialty: "star"
        }
    }

    var lowerWins: Bool { self == .resilience || self == .response }

    func levels() -> [Int] {
        switch self {
        case .sentiment: [65, 75, 82, 90, 95]
        case .savings: [100, 250, 500, 750, 1000]
        case .quality: [65, 75, 80, 85, 95]
        case .floor: [45, 55, 65, 75, 85]
        case .resilience: [6, 4, 3, 1, 0]
        case .response: [400, 250, 150, 75, 0]
        case .services: [1, 2, 4, 6, 9]
        case .variety: [1, 2, 3, 4]
        case .specialty: [-2, -1, 0, 1, 2]
        }
    }

    func format(_ value: Int) -> String {
        switch self {
        case .sentiment, .quality, .floor: "\(value)%"
        case .savings, .response: "$\(value)"
        case .specialty: value < -5 ? "Missing" : "\(value > 0 ? "+" : "")\(value) mood"
        default: String(value)
        }
    }

    func definition(flagship: ShipOffice) -> String {
        switch self {
        case .sentiment: "Guest mood at the end of each watch, including incidents."
        case .savings: "Keep enough for the remaining department plans, plus a growing reserve per day served under charter."
        case .quality: "Mean staff and supply coverage across the five departments."
        case .floor: "Every department must reach this coverage."
        case .resilience: "Keep the sum of all five strains at or below this level after handover."
        case .response: "Cap the cash used for this day’s incident."
        case .services: "Post enough desks and pay each of those desks in full."
        case .variety: "Run at least one fully funded desk in each of this many divisions."
        case .specialty: "Fund \(flagship.rawValue) in full and meet the specified mood effect before the 100% limit."
        }
    }

    func measured(_ entry: CharterWatch) -> Int {
        switch self {
        case .sentiment: entry.mood
        case .savings: entry.reserve
        case .quality: entry.average()
        case .floor: entry.coverage.values.min() ?? 0
        case .resilience: entry.totalStrain()
        case .response: entry.incident
        case .services: entry.funded.count
        case .variety: Set(entry.funded.keys.map(\.division)).count
        case .specialty: entry.flagshipEffect ?? -6
        }
    }

    func suggestion(_ entry: CharterWatch, flagship: ShipOffice) -> String {
        switch self {
        case .sentiment: "Review negative mood lines in Operations ledger and try a higher goodwill response."
        case .savings: "Test a lighter department plan and reserve room for incident charges."
        case .quality: "Try Average service in Planning lab to rebalance crew and supplies."
        case .floor: "Move relief crew to \(entry.weakest().title) or try Weakest station in Planning lab."
        case .resilience: "Aim for 80% coverage in \(entry.mostStrained().title) to clear a strain point."
        case .response: "Choose the free response or compare goodwill before spending."
        case .services: "Check spare funds and add a service bundle to meet the desk count."
        case .variety: "Post one desk from a missing division before adding more in the same division."
        case .specialty: "Review the \(flagship.rawValue) order. A partially funded office cannot earn this flag."
        }
    }
}

struct CharterClause: Codable, Equatable, Identifiable {
    let metric: CharterMetric
    var rank: Int
    var id: CharterMetric { metric }

    func target(on day: Int, terms: CharterTerms) -> Int {
        let options = metric.levels()
        let unit = options[min(max(0, rank), options.count - 1)]
        if metric == .savings {
            return (terms.arrival - day) * terms.dailyBase + (day - terms.start + 1) * unit
        }
        return unit
    }

    func grade(_ entry: CharterWatch, terms: CharterTerms) -> CharterResult {
        let required = target(on: entry.day, terms: terms)
        let actual = metric.measured(entry)
        let met = metric.lowerWins ? actual <= required : actual >= required
        return CharterResult(metric: metric, target: required, actual: actual, passed: met,
                             weight: (2 + rank) * (metric == terms.primary ? 2 : 1))
    }

    func instruction(terms: CharterTerms) -> String {
        let label = metric.format(metric.levels()[rank])
        if metric == .savings { return "\(label) per charter day above the base" }
        return (metric.lowerWins ? "At most " : "At least ") + label
    }

    mutating func shift(_ delta: Int) {
        rank = min(metric.levels().count - 1, max(0, rank + delta))
    }
}

enum CharterStyle: String, Codable, CaseIterable, Identifiable {
    case port = "Port ambassador", guest = "Five-star sailing", thrift = "Reserve keeper"
    case fleet = "Full house", culture = "Arts at sea", green = "Blue passage"
    var id: Self { self }

    func defaults() -> (ShipOffice, [CharterMetric]) {
        switch self {
        case .port: (.shore, [.quality, .response, .services])
        case .guest: (.hotel, [.sentiment, .floor, .resilience])
        case .thrift: (.market, [.savings, .response, .quality])
        case .fleet: (.freight, [.variety, .services, .resilience, .savings])
        case .culture: (.stage, [.specialty, .sentiment, .quality])
        case .green: (.eco, [.specialty, .variety, .floor])
        }
    }

    func draft(for voyage: WakeVoyage) -> CharterTerms {
        let (office, metrics) = defaults()
        let rank = self == .fleet ? 2 : 1
        let goals = metrics.map { CharterClause(metric: $0, rank: $0 == .specialty ? 2 : rank) }
        return CharterTerms(name: rawValue, start: voyage.day, arrival: voyage.days, dailyBase: voyage.plannedSpend,
                            flagship: office, primary: metrics.first ?? .quality, goals: goals)
    }
}

struct CharterTerms: Codable, Equatable {
    var name: String
    let start, arrival, dailyBase: Int
    var flagship: ShipOffice
    var primary: CharterMetric
    var goals: [CharterClause]

    func validate(in voyage: WakeVoyage) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (1...42).contains(name.count), (1...voyage.day).contains(start), arrival == voyage.days,
              (0...4_000).contains(dailyBase), dailyBase.isMultiple(of: 50),
              (2...5).contains(goals.count), Set(goals.map(\.metric)).count == goals.count,
              goals.contains(where: { $0.metric == primary }),
              goals.allSatisfy({ $0.metric.levels().indices.contains($0.rank) })
        else { throw WakeArchiveFault.invalid }
    }

    func unselected() -> [CharterMetric] {
        let existing = Set(goals.map(\.metric))
        return CharterMetric.allCases.filter { !existing.contains($0) }
    }

    mutating func include(_ metric: CharterMetric) {
        guard goals.count < 5, unselected().contains(metric) else { return }
        goals.append(.init(metric: metric, rank: 1))
    }

    mutating func remove(_ metric: CharterMetric) {
        guard goals.count > 2 else { return }
        goals.removeAll { $0.metric == metric }
        if primary == metric, let next = goals.first { primary = next.metric }
    }

    mutating func adjustDifficulty(_ change: Int) {
        for index in goals.indices { goals[index].shift(change) }
    }

    func totalWeight() -> Int {
        goals.reduce(0) { $0 + (2 + $1.rank) * ($1.metric == primary ? 2 : 1) }
    }

    func reserveFloor(day: Int) -> Int? {
        goals.first { $0.metric == .savings }?.target(on: day, terms: self)
    }

    func brief() -> String {
        goals.map { item in
            let role = item.metric == primary ? " ×2" : ""
            return "\(item.metric.rawValue)\(role) · \(item.instruction(terms: self))"
        }.joined(separator: "\n")
    }

    func feasibility(_ voyage: WakeVoyage) -> [String] {
        let forecast = voyage.forecast
        var notes: [String] = []
        if let floor = reserveFloor(day: voyage.day), floor > forecast.reserveAfterClose {
            notes.append("Find $\(floor - forecast.reserveAfterClose) today to reach the first reserve floor.")
        }
        if goals.contains(where: { $0.metric == .specialty }), !forecast.offices.lines.contains(where: { $0.office == flagship }) {
            notes.append("Post \(flagship.rawValue) before closing the day.")
        }
        if let goal = goals.first(where: { $0.metric == .services }) {
            let needed = goal.target(on: voyage.day, terms: self) - forecast.offices.lines.count
            if needed > 0 { notes.append("Post \(needed) more fully funded desks for the next flag.") }
        }
        return notes
    }
}

