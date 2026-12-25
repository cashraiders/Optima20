import Foundation

/// Shared by the onboard worksheet, watch forecast and anonymous port-service comparison.
enum WakeBaselineCoverage {
    nonisolated static func ratio(crew: Int, targetCrew: Int, allowance: Int, targetAllowance: Int,
                                  reserve: Int, plannedTotal: Int) -> Double {
        let funded = min(1, Double(max(0, reserve)) / Double(max(1, plannedTotal)))
        let staff = targetCrew > 0 ? min(1, Double(max(0, crew)) / Double(targetCrew)) : 0
        let supplies = targetAllowance > 0 ? min(1, Double(max(0, allowance)) * funded / Double(targetAllowance)) : 0
        return 0.6 * staff + 0.4 * supplies
    }
}

/// A watch advances only when the operator closes it. One completed watch is 1,440 simulated minutes.
struct WakeWatchForecast {
    let serviceWindow: String
    let charge: Int
    let moodAfterClose: Int
    let reserveAfterClose: Int
    let weakest: WakeDepartment
    let averageCoverage: Double
    let weakestCoverage: Double
    let minutesSinceDeparture: Int
    let offices: OfficeDay

    init(_ voyage: WakeVoyage) {
        let profile = voyage.demandProfile
        serviceWindow = profile.windowName
        let targets = profile.allocations
        let levels = WakeDepartment.allCases.map { station in
            (station, voyage.coverage(for: station, target: targets[station] ?? station.openingAllocation))
        }
        let lowest = levels.min { $0.1 < $1.1 } ?? (.cabins, 0)
        weakest = lowest.0
        weakestCoverage = lowest.1
        averageCoverage = levels.reduce(0) { $0 + $1.1 } / Double(levels.count)
        minutesSinceDeparture = (voyage.isComplete ? voyage.days : voyage.day - 1) * 1_440
        offices = voyage.settlement()
        charge = offices.service + offices.extra
        reserveAfterClose = voyage.cash - charge
        let delta = voyage.isComplete ? 0 : Int(((averageCoverage - 0.75) * 12 + (weakestCoverage - 0.75) * 6).rounded())
        moodAfterClose = min(100, max(0, voyage.mood + delta + offices.mood))
    }
}

extension WakeVoyage {
    func isPortCall(day: Int) -> Bool {
        guard (1...days).contains(day) else { return false }
        let interval = route == .nordic || route == .adriatic ? 2 : 3
        return day == 1 || day == days || day.isMultiple(of: interval)
    }

    /// Embarkation and arrival concentrate requests at the cabins and crew desk.
    /// Fjord and Adriatic itineraries alternate port service and sea days more frequently.
    var demandProfile: WakeServicePreset {
        if day == 1 || day == days { return .turnaround }
        return isPortCall(day: day) ? .balanced : .seaDay
    }

    var forecast: WakeWatchForecast { WakeWatchForecast(self) }

    /// Low coverage creates follow-up work. Stations with adequate capacity clear one level per watch.
    mutating func recordServiceCarryover() {
        let targets = demandProfile.allocations
        let next = WakeDepartment.allCases.map { station in
            let coverage = coverage(for: station, target: targets[station] ?? station.openingAllocation)
            let current = carryover(for: station)
            let adjustment = coverage < 0.65 ? 1 : (coverage >= 0.80 ? -1 : 0)
            return (station, min(3, max(0, current + adjustment)))
        }
        serviceStrain = Dictionary(uniqueKeysWithValues: next)
    }
}

enum WakeServicePreset: String, CaseIterable, Identifiable {
    var windowName: String { self == .balanced ? "Regular service" : title }
    case balanced, turnaround, seaDay, economy
    var id: String { rawValue }
    var title: String {
        switch self {
        case .balanced: "Balanced service"
        case .turnaround: "Port turnaround"
        case .seaDay: "Day at sea"
        case .economy: "Conserve reserve"
        }
    }
    var detail: String {
        switch self {
        case .balanced: "Meet the full service target at all five stations."
        case .turnaround: "Give cabin turnovers and reception more crew and supplies."
        case .seaDay: "Shift crew to pools, dining and entertainment while passengers stay aboard."
        case .economy: "Reduce the daily allowance and leave relief crew unassigned."
        }
    }

    var allocations: [WakeDepartment: WakeAllocation] {
        let figures: [(Int, Int)]
        switch self {
        case .balanced: return Dictionary(uniqueKeysWithValues: WakeDepartment.allCases.map {
            ($0, WakeAllocation(crew: $0.targetCrew, budget: $0.targetBudget))
        })
        case .turnaround: figures = [(10, 1_200), (6, 800), (3, 350), (3, 350), (6, 700)]
        case .seaDay: figures = [(4, 500), (8, 1_000), (6, 750), (7, 850), (3, 400)]
        case .economy: figures = [(5, 550), (5, 650), (3, 300), (3, 300), (4, 400)]
        }
        return Dictionary(uniqueKeysWithValues: zip(WakeDepartment.allCases, figures).map {
            ($0.0, WakeAllocation(crew: $0.1.0, budget: $0.1.1))
        })
    }
}
