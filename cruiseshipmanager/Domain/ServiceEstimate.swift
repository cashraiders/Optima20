import Foundation

/// Quotes are fixed when a watch opens, so an incident remains reproducible after relaunch.
struct WakeServiceEstimate {
    let cost: Int
    let mood: Int

    static func plan(aboard voyage: WakeVoyage, station: WakeDepartment,
                     reserve: Int, effort: Int, goodwill: Int) -> WakeServiceEstimate {
        let staffing = voyage.allocation(for: station).crew
        let shortfall = max(0, voyage.serviceTarget(for: station).crew - staffing)
        let readiness = voyage.coverage(for: station)
        let surcharge = reserve == 0 ? 0 : min(4, shortfall) * effort
        let serviceLoss = Int(((1 - readiness) * Double(effort) / 8).rounded())
        let mood = min(100 - voyage.mood, max(-voyage.mood, goodwill - serviceLoss))
        return WakeServiceEstimate(cost: reserve + surcharge, mood: mood)
    }
}

extension WakeVoyage {
    func watchContext(at department: WakeDepartment, report: String) -> String {
        let actual = allocation(for: department).crew
        let target = serviceTarget(for: department).crew
        if actual < target {
            return "\(report) The \(department.title.lowercased()) team needs \(target - actual) more crew to meet its service target."
        }
        if actual > target {
            return "\(report) The \(department.title.lowercased()) team has \(actual - target) crew above its service target."
        }
        return "\(report) The \(department.title.lowercased()) team has its full service complement of \(target)."
    }
}
