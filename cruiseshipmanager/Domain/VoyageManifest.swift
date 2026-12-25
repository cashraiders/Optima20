import Foundation

enum WakeRoute: String, Codable, CaseIterable, Identifiable {
    case riviera, aegean, nordic, adriatic

    var id: String { rawValue }
    var title: String {
        switch self {
        case .riviera: "Riviera Passage"
        case .aegean: "Aegean Crossing"
        case .nordic: "Fjord Passage"
        case .adriatic: "Adriatic Run"
        }
    }
    var region: String {
        switch self {
        case .riviera: "Western Mediterranean"
        case .aegean: "Aegean Sea"
        case .nordic: "Norwegian coast"
        case .adriatic: "Adriatic Sea"
        }
    }
    var origin: String {
        switch self {
        case .riviera: "Barcelona"
        case .aegean: "Athens"
        case .nordic: "Bergen"
        case .adriatic: "Venice"
        }
    }
    var destination: String {
        switch self {
        case .riviera: "Marseille"
        case .aegean: "Rhodes"
        case .nordic: "Ålesund"
        case .adriatic: "Dubrovnik"
        }
    }
}

enum WakeDepartment: String, Codable, CaseIterable, Identifiable {
    case cabins, dining, pools, entertainment, crew

    var id: String { rawValue }
    var title: String {
        switch self {
        case .cabins: "Cabins"
        case .dining: "Dining"
        case .pools: "Pools"
        case .entertainment: "Entertainment"
        case .crew: "Crew"
        }
    }
    var symbol: String {
        switch self {
        case .cabins: "bed.double"
        case .dining: "fork.knife"
        case .pools: "water.waves"
        case .entertainment: "theatermasks"
        case .crew: "person.2"
        }
    }
    var brief: String {
        switch self {
        case .cabins: "Turnovers, linens and guest requests."
        case .dining: "Galleys, table service and provisions."
        case .pools: "Deck coverage, cleaning and towels."
        case .entertainment: "Performances, hosts and equipment."
        case .crew: "Relief cover, rest and handovers."
        }
    }
    var targetCrew: Int {
        switch self {
        case .cabins, .dining: 7
        case .pools, .entertainment: 5
        case .crew: 4
        }
    }
    var targetBudget: Int {
        switch self {
        case .cabins: 850
        case .dining: 900
        case .pools: 550
        case .entertainment: 600
        case .crew: 500
        }
    }
    var openingAllocation: WakeAllocation {
        switch self {
        case .cabins: WakeAllocation(crew: 6, budget: 750)
        case .dining: WakeAllocation(crew: 7, budget: 850)
        case .pools: WakeAllocation(crew: 4, budget: 450)
        case .entertainment: WakeAllocation(crew: 4, budget: 500)
        case .crew: WakeAllocation(crew: 4, budget: 450)
        }
    }
}

struct WakeAllocation: Codable, Equatable {
    var crew: Int
    var budget: Int
}

struct WakeResponse: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let detail: String
    let cost: Int
    let moodDelta: Int
    let report: String
}

struct WakeIncident: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let detail: String
    let department: WakeDepartment
    let options: [WakeResponse]
}

enum WakeLogKind: String, Codable { case opening, watch, incident, completion }

struct WakeLogEntry: Identifiable, Codable, Equatable {
    let id: UUID
    let day: Int
    let kind: WakeLogKind
    let title: String
    let detail: String
    let cashDelta: Int
    let moodDelta: Int

    init(day: Int, kind: WakeLogKind, title: String, detail: String, cashDelta: Int = 0, moodDelta: Int = 0) {
        self.id = UUID()
        self.day = day
        self.kind = kind
        self.title = title
        self.detail = detail
        self.cashDelta = cashDelta
        self.moodDelta = moodDelta
    }
}

struct WakeVoyage: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    let route: WakeRoute
    let days: Int
    var day: Int
    var isComplete: Bool
    var cash: Int
    var mood: Int
    var allocations: [WakeDepartment: WakeAllocation]
    var pendingIncident: WakeIncident?
    var history: [WakeLogEntry]
    var presentedIncidents: Set<String>

    // Optional fields decode pre-simulation archives without rewriting their history or quotes.
    var scenarioSeed: UInt64?
    var serviceStrain: [WakeDepartment: Int]?
    var savedPlan: [WakeDepartment: WakeAllocation]?
    // Absent until first dispatch. Legacy watches retain all of their original prices.
    var plant: PlantStation?
    var hotel: HotelStation?
    var galley: GalleyStation?
    var shore: ShoreStation?
    var roster: RosterStation?
    var dispatchLog: [OfficeDay]?
    var extensionFile: VoyageExtensionFile?
    var charter: SailingCharter?
    var press: PressStation? {
        get { extensionFile?.desks.press }
        set { optionalDesks.press = newValue }
    }
    var stage: StageStation? {
        get { extensionFile?.desks.stage }
        set { optionalDesks.stage = newValue }
    }
    var club: ClubStation? {
        get { extensionFile?.desks.club }
        set { optionalDesks.club = newValue }
    }
    var survey: SurveyStation? {
        get { extensionFile?.desks.survey }
        set { optionalDesks.survey = newValue }
    }
    var eco: EcoStation? {
        get { extensionFile?.desks.eco }
        set { optionalDesks.eco = newValue }
    }
    var market: MarketStation? {
        get { extensionFile?.desks.market }
        set { optionalDesks.market = newValue }
    }
    var freight: FreightStation? {
        get { extensionFile?.desks.freight }
        set { optionalDesks.freight = newValue }
    }

    private var optionalDesks: VoyageExtensionFile.Desks {
        get { extensionFile?.desks ?? .init() }
        set { extensionFile = newValue.isEmpty ? nil : .posted(newValue) }
    }

    var replaySeed: UInt64 {
        scenarioSeed ?? id.uuidString.utf8.reduce(UInt64(5381)) { ($0 &* 33) ^ UInt64($1) }
    }

    func carryover(for department: WakeDepartment) -> Int { serviceStrain?[department] ?? 0 }

    var crewCapacity: Int { 28 }
    var dailyBudgetLimit: Int { 4_000 }
    var allocatedCrew: Int { allocations.values.reduce(0) { $0 + $1.crew } }
    var plannedSpend: Int { allocations.values.reduce(0) { $0 + $1.budget } }

    func allocation(for department: WakeDepartment) -> WakeAllocation {
        allocations[department] ?? department.openingAllocation
    }

    /// Every deck and incident uses the same watch-specific targets as the end-of-day forecast.
    func serviceTarget(for station: WakeDepartment) -> WakeAllocation {
        demandProfile.allocations[station] ?? station.openingAllocation
    }

    /// Resource coverage capped at full service. The reserve may fund only part of today's plan.
    func coverage(for department: WakeDepartment) -> Double {
        coverage(for: department, target: serviceTarget(for: department))
    }

    func coverage(for department: WakeDepartment, target: WakeAllocation) -> Double {
        let allocation = allocation(for: department)
        let baseline = WakeBaselineCoverage.ratio(crew: allocation.crew, targetCrew: target.crew,
                                                  allowance: allocation.budget, targetAllowance: target.budget,
                                                  reserve: cash, plannedTotal: plannedSpend)
        return baseline * (1 - 0.06 * Double(carryover(for: department)))
    }

    static func embark(name: String, route: WakeRoute, days: Int, seed: UInt64? = nil) -> WakeVoyage {
        let stations = WakeDepartment.allCases.map { ($0, $0.openingAllocation) }
        return WakeVoyage(id: UUID(), name: name, route: route, days: days, day: 1,
                          isComplete: false, cash: days * 4_000, mood: 82,
                          allocations: Dictionary(uniqueKeysWithValues: stations), pendingIncident: nil,
                          history: [.init(day: 1, kind: .opening, title: "Voyage opened", detail: "\(route.origin) to \(route.destination) · \(days) days. Opening reserve set at $\(days * 4_000).")],
                          presentedIncidents: [], scenarioSeed: seed)
    }
}

/// Keep the large optional orders out of the stack frame used by every preview and SwiftUI view.
/// The indirect case has value semantics. Copying an old order for undo only retains its payload.
indirect enum VoyageExtensionFile: Codable, Equatable {
    struct Desks: Codable, Equatable {
        var stage: StageStation?
        var club: ClubStation?
        var press: PressStation?
        var eco: EcoStation?
        var survey: SurveyStation?
        var market: MarketStation?
        var freight: FreightStation?

        var isEmpty: Bool {
            stage == nil && club == nil && press == nil && eco == nil && survey == nil && market == nil && freight == nil
        }
    }
    case posted(Desks)

    var desks: Desks {
        switch self { case .posted(let desks): return desks }
    }
}
