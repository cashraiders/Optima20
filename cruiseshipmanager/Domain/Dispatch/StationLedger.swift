import Foundation

enum DeskDivision: String, CaseIterable, Identifiable {
    case service = "Ship services", culture = "Life on board", discovery = "Marine discovery", trade = "Commerce"
    var id: Self { self }
    var offices: [ShipOffice] { ShipOffice.allCases.filter { $0.division == self } }
}

enum ShipOffice: String, CaseIterable, Identifiable, Codable {
    case shore = "Shore desk", roster = "Crew rotation", plant = "Engine room", hotel = "Guest services", galley = "Galley"
    case stage = "Show production", club = "Sports club", press = "Ship press"
    case eco = "Sustainability", survey = "Discovery lab", market = "Boutiques", freight = "Freight desk"
    var id: Self { self }

    var division: DeskDivision {
        switch self {
        case .shore, .roster, .plant, .hotel, .galley: .service
        case .stage, .club, .press: .culture
        case .eco, .survey: .discovery
        case .market, .freight: .trade
        }
    }

    var symbol: String {
        switch self {
        case .shore: "ferry"
        case .roster: "person.3.sequence"
        case .plant: "gearshape.2"
        case .hotel: "bell"
        case .galley: "fork.knife"
        case .stage: "theatermasks"
        case .club: "trophy"
        case .press: "newspaper"
        case .eco: "leaf"
        case .survey: "binoculars"
        case .market: "bag"
        case .freight: "shippingbox"
        }
    }

    var brief: String {
        switch self {
        case .shore: "Time the approach, release tour groups and plan the last tender."
        case .roster: "Balance three shifts, reserve relief cover and develop skills."
        case .plant: "Match power and water demand, maintain equipment and plan fuel use."
        case .hotel: "Prepare cabins, replenish linen and manage guest requests and bookings."
        case .galley: "Order provisions, set menus and balance kitchen capacity."
        case .stage: "Rehearse a show, cast the company and fill the house."
        case .club: "Set up fixtures and coach a shipboard league."
        case .press: "Commission stories, lay out the daily paper and reach readers."
        case .eco: "Separate waste and plan recycling at the next port."
        case .survey: "Organize fieldwork, process samples and share discoveries."
        case .market: "Choose stock, set prices and track sales."
        case .freight: "Accept deliveries, stow cargo and meet port deadlines."
        }
    }

    func report(in voyage: WakeVoyage) -> StationOutcome? {
        switch self {
        case .shore: voyage.shore?.outcome(for: voyage)
        case .roster: voyage.roster?.outcome(for: voyage)
        case .plant: voyage.plant?.outcome(for: voyage)
        case .hotel: voyage.hotel?.outcome(for: voyage)
        case .galley: voyage.galley?.outcome(for: voyage)
        case .stage: voyage.stage?.outcome(for: voyage)
        case .club: voyage.club?.outcome(for: voyage)
        case .press: voyage.press?.outcome(for: voyage)
        case .eco: voyage.eco?.outcome(for: voyage)
        case .survey: voyage.survey?.outcome(for: voyage)
        case .market: voyage.market?.outcome(for: voyage)
        case .freight: voyage.freight?.outcome(for: voyage)
        }
    }
}

/// Each station is charged only at close. An unfunded request cannot earn positive mood.
/// Largest remainders preserve every last dollar without prioritising the first station.
struct OfficeReceipt: Identifiable, Codable, Equatable {
    let office: ShipOffice
    let quote: StationOutcome
    let paid: Int
    var id: ShipOffice { office }
    var effect: Int { paid == quote.cost ? quote.mood : min(0, quote.mood) - 1 }

    static func distribute(_ orders: [(ShipOffice, StationOutcome)], available: Int) -> [Self] {
        let total = orders.reduce(0) { $0 + $1.1.cost }
        let limit = min(total, max(0, available))
        let denominator = max(1, total)
        var paid = orders.map { $0.1.cost * limit / denominator }
        let fractions = orders.map { $0.1.cost * limit % denominator }
        let priority = orders.indices.sorted { lhs, rhs in
            fractions[lhs] == fractions[rhs] ? lhs < rhs : fractions[lhs] > fractions[rhs]
        }
        for index in priority.prefix(limit - paid.reduce(0,+)) { paid[index] += 1 }
        return orders.indices.map { Self(office: orders[$0].0, quote: orders[$0].1, paid: paid[$0]) }
    }

    func verify() throws {
        guard (0...180).contains(quote.cost), paid >= 0, paid <= quote.cost,
              (-4...2).contains(quote.mood), (1...240).contains(quote.summary.count)
        else { throw WakeArchiveFault.invalid }
    }
}

struct OfficeDay: Codable, Equatable, Identifiable {
    let day: Int
    let service: Int
    let lines: [OfficeReceipt]
    var id: Int { day }
    var extra: Int { lines.reduce(0) { $0 + $1.paid } }
    var shortfall: Int { lines.reduce(0) { $0 + $1.quote.cost - $1.paid } }
    var mood: Int { lines.reduce(0) { $0 + $1.effect } }

    func check(against entry: WakeLogEntry) throws {
        guard day == entry.day, (0...4000).contains(service), !lines.isEmpty,
              Set(lines.map(\.office)).count == lines.count else { throw WakeArchiveFault.invalid }
        try lines.forEach { try $0.verify() }
        guard service + extra == -entry.cashDelta,
              lines == OfficeReceipt.distribute(lines.map { ($0.office, $0.quote) }, available: extra)
        else { throw WakeArchiveFault.invalid }
    }

    func logNote() -> String {
        guard !lines.isEmpty else { return "" }
        let prefix = shortfall > 0 ? " $\(shortfall) unfunded. Unfunded teams lost a mood point." : ""
        let detail = lines.map { "\($0.office.rawValue) · $\($0.paid) · \($0.quote.summary)" }.joined(separator: "\n")
        return prefix + "\n" + detail
    }
}

extension WakeVoyage {
    var runningOffices: Bool { plant != nil || galley != nil || shore != nil || hotel != nil || roster != nil || extensionFile != nil }

    func settlement() -> OfficeDay {
        let service = isComplete ? 0 : min(plannedSpend, cash)
        guard runningOffices, !isComplete else { return OfficeDay(day: day, service: service, lines: []) }
        let orders: [(ShipOffice, StationOutcome)] = ShipOffice.allCases.compactMap { office in
            office.report(in: self).map { (office, $0) }
        }
        let receipts = OfficeReceipt.distribute(orders, available: cash - service)
        return OfficeDay(day: day, service: service, lines: receipts)
    }

    /// The immutable argument also protects a chart rehearsal from accidentally posting orders.
    mutating func finishOffices(_ report: OfficeDay, recording: Bool) {
        guard !report.lines.isEmpty else { return }
        let snapshot = self
        plant?.close(snapshot)
        hotel?.close(snapshot)
        galley?.close(snapshot)
        shore?.close(snapshot)
        roster?.close(snapshot)
        if var desks = extensionFile?.desks {
            desks.stage?.close(snapshot)
            desks.club?.close(snapshot)
            desks.press?.close(snapshot)
            desks.eco?.close(snapshot)
            desks.survey?.close(snapshot)
            desks.market?.close(snapshot)
            desks.freight?.close(snapshot)
            extensionFile = .posted(desks)
        }
        if recording {
            if dispatchLog == nil { dispatchLog = [] }
            dispatchLog?.append(report)
        }
    }

    func checkOffices() throws {
        guard runningOffices else {
            if dispatchLog != nil { throw WakeArchiveFault.invalid }
            return
        }
        try plant?.validate(for: self)
        try galley?.validate(for: self)
        try hotel?.validate(for: self)
        try roster?.validate(for: self)
        try shore?.validate(for: self)
        let extras = extensionFile?.desks
        guard extras?.isEmpty != true else { throw WakeArchiveFault.invalid }
        try extras?.stage?.validate(for: self)
        try extras?.club?.validate(for: self)
        try extras?.press?.validate(for: self)
        try extras?.eco?.validate(for: self)
        try extras?.survey?.validate(for: self)
        try extras?.market?.validate(for: self)
        try extras?.freight?.validate(for: self)
        let dailyRecords: [ShipOffice: [Int]] = [
            .shore: shore?.calls.map(\.day) ?? [],
            .roster: roster?.log.map(\.day) ?? [],
            .plant: plant?.log.map(\.day) ?? [],
            .hotel: hotel?.reviews.map(\.day) ?? [],
            .galley: galley?.receipts.map(\.day) ?? [],
            .stage: extras?.stage?.log.map(\.day) ?? [],
            .club: extras?.club?.log.map(\.day) ?? [],
            .press: extras?.press?.log.map(\.day) ?? [],
            .eco: extras?.eco?.log.map(\.day) ?? [],
            .survey: extras?.survey?.log.map(\.day) ?? [],
            .market: extras?.market?.log.map(\.day) ?? [],
            .freight: extras?.freight?.log.map(\.day) ?? []
        ]
        guard let log = dispatchLog else {
            guard dailyRecords.values.allSatisfy(\.isEmpty), !isComplete else {
                throw WakeArchiveFault.invalid
            }
            return
        }
        let entries = history.filter { $0.kind == .watch }
        guard !log.isEmpty, log.count <= entries.count else { throw WakeArchiveFault.invalid }
        for (office, days) in dailyRecords {
            let billed = log.filter { report in report.lines.contains { $0.office == office } }
            guard days == billed.map(\.day) else { throw WakeArchiveFault.invalid }
        }
        var previous = Set<ShipOffice>()
        for (report, entry) in zip(log, entries.suffix(log.count)) {
            try report.check(against: entry)
            let offices = Set(report.lines.map(\.office))
            guard previous.isSubset(of: offices) else { throw WakeArchiveFault.invalid }
            previous = offices
        }
        var active = Set<ShipOffice>()
        if plant != nil { active.insert(.plant) }
        if hotel != nil { active.insert(.hotel) }
        if galley != nil { active.insert(.galley) }
        if shore != nil { active.insert(.shore) }
        if roster != nil { active.insert(.roster) }
        if extras?.stage != nil { active.insert(.stage) }
        if extras?.club != nil { active.insert(.club) }
        if extras?.press != nil { active.insert(.press) }
        if extras?.eco != nil { active.insert(.eco) }
        if extras?.survey != nil { active.insert(.survey) }
        if extras?.market != nil { active.insert(.market) }
        if extras?.freight != nil { active.insert(.freight) }
        guard previous.isSubset(of: active), !isComplete || previous == active else { throw WakeArchiveFault.invalid }
    }

    /// Cost and mood advance together in comparisons. Unresolved random incidents are excluded.
    mutating func projectDay(_ calculation: WakeWatchForecast, incident: Int = 0) {
        fileCharterWatch(calculation, incident: incident)
        finishOffices(calculation.offices, recording: false)
        recordServiceCarryover()
        cash = calculation.reserveAfterClose
        mood = calculation.moodAfterClose
        pendingIncident = nil
        if day == days { isComplete = true } else { openNextWatch() }
    }

    mutating func fileCharterWatch(_ calculation: WakeWatchForecast, incident: Int) {
        guard var contract = charter else { return }
        contract.record(self, calculation, incident: incident)
        charter = contract
    }

    mutating func openNextWatch() {
        guard !isComplete, day < days else { return }
        day += 1
        if let planned = charter?.calendar.consume(day: day) { allocations = planned }
    }
}

/// Undo affects posted orders only. Allocation and incident data belong to other workflows.
struct OfficeSnapshot {
    let shore: ShoreStation?
    let roster: RosterStation?
    let plant: PlantStation?
    let hotel: HotelStation?
    let galley: GalleyStation?
    let extensionFile: VoyageExtensionFile?

    init(_ voyage: WakeVoyage) {
        shore = voyage.shore
        roster = voyage.roster
        plant = voyage.plant
        hotel = voyage.hotel
        galley = voyage.galley
        extensionFile = voyage.extensionFile
    }

    func install(on voyage: inout WakeVoyage) {
        voyage.shore = shore
        voyage.roster = roster
        voyage.plant = plant
        voyage.hotel = hotel
        voyage.galley = galley
        voyage.extensionFile = extensionFile
    }
}
