import Foundation

extension ShipOffice {
    /// Bundle previews and individual editors both start from the station's standard opening order.
    /// Always seed from one snapshot so a selection's insertion order cannot change the quote.
    func commission(_ next: inout WakeVoyage, from origin: WakeVoyage) {
        switch self {
        case .shore: next.shore = origin.shore ?? .initial(origin)
        case .roster: next.roster = origin.roster ?? .initial(origin)
        case .plant: next.plant = origin.plant ?? .initial(origin)
        case .hotel: next.hotel = origin.hotel ?? .initial(origin)
        case .galley: next.galley = origin.galley ?? .initial(origin)
        case .stage: next.stage = origin.stage ?? .initial(origin)
        case .club: next.club = origin.club ?? .initial(origin)
        case .press: next.press = origin.press ?? .initial(origin)
        case .eco: next.eco = origin.eco ?? .initial(origin)
        case .survey: next.survey = origin.survey ?? .initial(origin)
        case .market: next.market = origin.market ?? .initial(origin)
        case .freight: next.freight = origin.freight ?? .initial(origin)
        }
    }
}

enum ServiceCollection: String, CaseIterable, Identifiable {
    case opening = "First sailing", research = "Field trip", gala = "Festival", weekend = "Family weekend"
    case retail = "Trading voyage", complete = "All desks"
    var id: Self { self }

    func roster() -> Set<ShipOffice> {
        switch self {
        case .opening: [.shore, .roster, .plant, .hotel, .galley]
        case .research: [.eco, .survey, .shore, .press]
        case .gala: [.stage, .club, .press, .market]
        case .weekend: [.club, .galley, .hotel, .shore]
        case .retail: [.market, .freight, .plant, .shore]
        case .complete: Set(ShipOffice.allCases)
        }
    }

    func additions(to posted: Set<ShipOffice>) -> Set<ShipOffice> {
        roster().subtracting(posted)
    }

    func description(posted: Set<ShipOffice>) -> String {
        let new = additions(to: posted)
        if new.isEmpty { return "Already posted" }
        return ShipOffice.allCases.filter(new.contains).map(\.rawValue).joined(separator: ", ")
    }
}

struct ServiceBundle: Equatable {
    let source: WakeVoyage
    let posted: Set<ShipOffice>
    let originalCharge: Int
    var selected: Set<ShipOffice> = []
    var required: Set<ShipOffice> = []
    var dailyLimit: Int
    var includeAllDivisions = false

    init(_ voyage: WakeVoyage) {
        source = voyage
        let quote = voyage.settlement()
        posted = Set(quote.lines.map(\.office))
        originalCharge = quote.extra
        dailyLimit = min(2200, max(500, ((quote.extra + 449) / 50) * 50))
    }

    func propose() -> WakeVoyage {
        var next = source
        guard !source.isComplete else { return next }
        for office in ShipOffice.allCases where selected.contains(office) && !posted.contains(office) {
            office.commission(&next, from: source)
        }
        return next
    }

    mutating func toggle(_ office: ShipOffice) {
        guard !posted.contains(office), !required.contains(office) else { return }
        if !selected.insert(office).inserted { selected.remove(office) }
    }

    mutating func require(_ office: ShipOffice) {
        guard !posted.contains(office) else { return }
        if required.insert(office).inserted { selected.insert(office) } else { required.remove(office) }
    }

    mutating func select(_ collection: ServiceCollection) {
        selected = required.union(collection.additions(to: posted))
    }

    mutating func chooseDivision(_ division: DeskDivision) {
        let open = Set(division.offices).subtracting(posted).subtracting(required)
        if open.isSubset(of: selected) { selected.subtract(open) }
        else { selected.formUnion(open) }
    }

    mutating func reset() {
        required.removeAll()
        selected.removeAll()
    }

    func lockedNames() -> [String] {
        ShipOffice.allCases.filter(required.contains).map(\.rawValue)
    }

    func available() -> [ShipOffice] {
        ShipOffice.allCases.filter { !posted.contains($0) && !selected.contains($0) }
    }

    func divisionCount() -> Int {
        Set(posted.union(selected).map(\.division)).count
    }

    func limitForFullFunding() -> Int {
        max(0, min(dailyLimit, source.cash - source.plannedSpend))
    }

    func selectionWarning() -> String? {
        guard !selected.isEmpty else { return "Pick at least one new desk." }
        if source.isComplete { return "This passage is complete." }
        if !required.isSubset(of: selected) || !posted.isDisjoint(with: selected) { return "The selections changed. Review the bundle." }
        if includeAllDivisions && divisionCount() < DeskDivision.allCases.count { return "One or more divisions are missing." }
        return nil
    }

    func today() -> BundleQuote {
        let candidate = propose()
        return .init(bundle: self, forecast: candidate.forecast)
    }
}

struct BundleQuote {
    let bundle: ServiceBundle
    let forecast: WakeWatchForecast

    func delta() -> Int {
        forecast.offices.extra - bundle.originalCharge
    }

    func estimate() -> Int {
        forecast.offices.extra + forecast.offices.shortfall
    }

    func overrun() -> Int {
        max(0, estimate() - bundle.limitForFullFunding())
    }

    func orderNames() -> [String] {
        ShipOffice.allCases.filter(bundle.selected.contains).map(\.rawValue)
    }

    func blockReason() -> String? {
        if let message = bundle.selectionWarning() { return message }
        if overrun() > 0 { return "The desk total exceeds available funds or the cap by $\(overrun())." }
        return nil
    }

    func line(_ office: ShipOffice) -> OfficeReceipt? {
        forecast.offices.lines.first { $0.id == office }
    }

    func shiftedOrders() -> [OfficeReceipt] {
        let baseline = bundle.source.settlement()
        return forecast.offices.lines.filter { item in
            guard let before = baseline.lines.first(where: { $0.id == item.id }) else { return false }
            return item != before
        }
    }

    func topContributor() -> OfficeReceipt? {
        forecast.offices.lines.filter { bundle.selected.contains($0.id) && $0.effect > 0 }.max { $0.effect < $1.effect }
    }

    func summary() -> String {
        let change = delta()
        let fee = change >= 0 ? "+$\(change)" : "−$\(-change)"
        return "\(bundle.selected.count) new · \(fee) today · \(forecast.moodAfterClose)% mood"
    }
}

enum BundleObjective: String, CaseIterable {
    case impact = "Mood", footprint = "Variety", size = "Desk count"

    func merit(_ quote: BundleQuote) -> Int {
        let effect = quote.forecast.offices.mood
        let count = quote.bundle.selected.count
        let coverage = quote.bundle.divisionCount()
        let fee = quote.estimate()
        switch self {
        case .impact: return effect * 5_000 + coverage * 40 - fee
        case .footprint: return coverage * 100_000 + effect * 1000 - fee
        case .size: return count * 100_000 + effect * 1000 - fee
        }
    }
}

struct BundleSearch {
    let draft: ServiceBundle
    let objective: BundleObjective

    func nextOptions(_ plan: ServiceBundle) -> [BundleQuote] {
        let occupied = Set(plan.selected.union(plan.posted).map(\.division))
        let needDistinct = plan.includeAllDivisions && occupied.count < DeskDivision.allCases.count
        var rows: [BundleQuote] = []
        for desk in plan.available() where !Task.isCancelled {
            if needDistinct && occupied.contains(desk.division) { continue }
            var next = plan
            next.toggle(desk)
            let quote = next.today()
            if quote.overrun() == 0 { rows.append(quote) }
        }
        return rows
    }

    /// Greedy draft followed by a local single-desk exchange. Every alternative is repriced
    /// with all dependencies, including a change to any order already posted.
    func suggest() -> BundleQuote {
        var plan = draft
        plan.selected = plan.required
        var best = plan.today()
        while !Task.isCancelled {
            let quotes = nextOptions(best.bundle)
            guard let next = quotes.max(by: { objective.merit($0) < objective.merit($1) }) else { break }
            if best.blockReason() == nil && objective.merit(next) <= objective.merit(best) { break }
            best = next
        }
        return exchange(best)
    }

    func exchange(_ opening: BundleQuote) -> BundleQuote {
        var best = opening
        let plan = opening.bundle
        let canRemove = plan.selected.subtracting(plan.required)
        for old in ShipOffice.allCases where canRemove.contains(old) && !Task.isCancelled {
            var smaller = plan
            smaller.toggle(old)
            for quote in nextOptions(smaller) where quote.blockReason() == nil {
                if best.blockReason() != nil || objective.merit(quote) > objective.merit(best) { best = quote }
            }
        }
        return best
    }
}

struct BundleOutlook {
    let quote: BundleQuote
    let rows: [ProjectedSettlement]

    init(_ bundle: ServiceBundle, buffer: Int) {
        quote = bundle.today()
        rows = DispatchHorizon(source: bundle.propose(), buffer: buffer).calculate()
    }

    func totalFees() -> Int {
        rows.reduce(0) { $0 + $1.desk.extra }
    }

    func mostExpensiveDay() -> ProjectedSettlement? {
        rows.max { $0.desk.extra < $1.desk.extra }
    }

    func firstUnfunded() -> Int? {
        rows.first { $0.departmentGap > 0 || $0.desk.shortfall > 0 }?.day
    }

    func report() -> String {
        var text = [quote.bundle.source.name, quote.summary(), quote.orderNames().joined(separator: ", ")]
        for row in rows { text.append("Day \(row.day) · \(row.reconciliation()) · $\(row.balance) left") }
        return text.joined(separator: "\n")
    }
}

