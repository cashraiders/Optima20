import Foundation

/// A whitelist of anonymous workload parameters. The request has no field for voyage identity or logbook entries.
nonisolated struct HarborWatchInput: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let station: String
    var crew: Int
    var allowance: Int
    var reserve: Int
    var plannedTotal: Int

    @MainActor
    init(voyage: WakeVoyage, station: WakeDepartment) {
        schemaVersion = 1
        self.station = station.rawValue
        let allocation = voyage.allocation(for: station)
        crew = allocation.crew
        allowance = allocation.budget
        reserve = voyage.cash
        plannedTotal = voyage.plannedSpend
    }

    @MainActor
    var baseline: Double? {
        guard schemaVersion == 1, let department = WakeDepartment(rawValue: station),
              (0...12).contains(crew), (0...2000).contains(allowance), allowance.isMultiple(of: 50),
              (0...56000).contains(reserve), (0...4000).contains(plannedTotal),
              plannedTotal.isMultiple(of: 50), plannedTotal >= allowance else { return nil }
        return WakeBaselineCoverage.ratio(crew: crew, targetCrew: department.targetCrew,
                                          allowance: allowance, targetAllowance: department.targetBudget,
                                          reserve: reserve, plannedTotal: plannedTotal)
    }
}
