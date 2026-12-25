import Foundation

/// Compare only closed watches. A repeated observation is a sighting, not a counted individual.
struct SurveyTransect {
    let voyage: WakeVoyage
    let history: [SurveyDay]
    let approved: Set<Int>

    init(_ voyage: WakeVoyage, station: SurveyStation) {
        self.voyage = voyage
        history = station.log
        approved = Set(station.library().published.map(\.id))
    }

    func group(_ day: Int, division: SurveyDivision) -> Bool {
        let air = HarborAir.sample(voyage, day: day)
        switch division {
        case .route: return voyage.isPortCall(day: day)
        case .swell: return air.swell >= 14
        case .rain: return air.rain >= 35
        case .half: return day <= (voyage.days + 1) / 2
        }
    }

    func sample(_ division: SurveyDivision, primary: Bool, verifiedOnly: Bool) -> SurveyBand {
        let days = history.filter { group($0.day, division: division) == primary }
        let items = days.flatMap(\.finds).filter { !verifiedOnly || approved.contains($0.id) }
        return SurveyBand(days: days, items: items)
    }

    func effortBias(_ a: SurveyBand, _ b: SurveyBand) -> String {
        guard a.sessions() > 0 && b.sessions() > 0 else { return "Run sessions in both groups to compare rates." }
        let size = min(a.sessions(), b.sessions())
        if size < 3 { return "One group has fewer than three sessions. Treat the contrast as provisional." }
        if size * 2 < max(a.sessions(), b.sessions()) { return "Sampling effort is uneven. Compare hits per session." }
        return "Comparable effort. Weather and equipment choices may still explain a difference."
    }

    func overlap(_ a: SurveyBand, _ b: SurveyBand) -> Int {
        let all = a.kinds().union(b.kinds())
        return a.kinds().intersection(b.kinds()).count * 100 / max(1, all.count)
    }

    func contrast(_ a: SurveyBand, _ b: SurveyBand) -> SurveyKind? {
        guard a.sessions() > 0, b.sessions() > 0 else { return nil }
        let keys = SurveyKind.allCases.filter { a.rate($0) != b.rate($0) }
        return keys.max { abs(a.rate($0) - b.rate($0)) < abs(a.rate($1) - b.rate($1)) }
    }

    func followUp(_ a: SurveyBand, _ b: SurveyBand, field: SurveyField) -> SurveyKind? {
        let exclusive = a.kinds().symmetricDifference(b.kinds())
        let choices = SurveyKind.allCases.filter { exclusive.contains($0) && field.bestSlot(for: $0) != nil }
        return choices.max { a.frequency($0) + b.frequency($0) < a.frequency($1) + b.frequency($1) }
    }
}

enum SurveyDivision: String, CaseIterable {
    case route = "Port / Sea", swell = "Swell 14+ / Lower", rain = "Rain 35+ / Drier", half = "First half / Second half"
}

struct SurveyBand {
    let days: [SurveyDay]
    let items: [SurveyFind]

    func sessions() -> Int {
        days.reduce(0) { $0 + $1.ran }
    }

    func kinds() -> Set<SurveyKind> {
        Set(items.map(\.kind))
    }

    func frequency(_ kind: SurveyKind) -> Int {
        items.filter { $0.kind == kind }.count
    }

    func rate(_ kind: SurveyKind) -> Int {
        100 * frequency(kind) / max(1, sessions())
    }

    func medianQuality() -> Int? {
        let scores = items.map(\.quality).sorted()
        guard !scores.isEmpty else { return nil }
        return (scores[(scores.count - 1) / 2] + scores[scores.count / 2]) / 2
    }

    func strongestSlot() -> SurveySlot? {
        let counts = Dictionary(grouping: items, by: \.slot)
        guard !counts.isEmpty else { return nil }
        return SurveySlot.allCases.max { (counts[$0]?.count ?? 0) < (counts[$1]?.count ?? 0) }
    }

    func summary() -> String {
        let value = medianQuality().map(String.init) ?? "—"
        return "\(days.count) days · \(sessions()) sessions · \(items.count) hits · median score \(value)"
    }
}
