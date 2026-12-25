import Foundation

/// A forward view never guesses future incident choices. The selected daily buffer is applied
/// before the simulated settlement, in the same order as an actual incident payment.
struct DispatchHorizon: Equatable {
    let source: WakeVoyage
    var buffer = 0
    var threshold = 1_000

    func calculate() -> [ProjectedSettlement] {
        var current = source
        var rows: [ProjectedSettlement] = []
        while !current.isComplete && !Task.isCancelled {
            let reserve = current.cash
            let retained = min(reserve, buffer)
            current.cash -= retained
            let result = current.forecast
            rows.append(ProjectedSettlement(day: current.day, opening: reserve, contingency: retained, desk: result.offices,
                                            mood: result.moodAfterClose, balance: result.reserveAfterClose,
                                            targetMiss: result.reserveAfterClose < threshold,
                                            departmentGap: current.plannedSpend - result.offices.service))
            current.projectDay(result)
        }
        return rows
    }

    /// The remaining free allowance excludes the operator's arrival floor and forecast costs.
    func slack(_ rows: [ProjectedSettlement]) -> Int {
        guard let last = rows.last else { return 0 }
        let unpaid = rows.reduce(0) { $0 + $1.departmentGap + $1.desk.shortfall + buffer - $1.contingency }
        return (last.balance - threshold - unpaid) / max(1, rows.count)
    }

    func firstConcern(_ rows: [ProjectedSettlement]) -> String {
        if let day = rows.first(where: { $0.departmentGap > 0 || $0.desk.shortfall > 0 || $0.contingency < buffer }) {
            return "Day \(day.day) runs short. Reduce orders or the daily department plan."
        }
        if let below = rows.first(where: \.targetMiss) { return "The reserve falls below your floor on day \(below.day)." }
        return "Every planned watch is funded and the arrival floor is intact."
    }
}

struct ProjectedSettlement: Identifiable {
    let day: Int
    let opening: Int
    let contingency: Int
    let desk: OfficeDay
    let mood: Int
    let balance: Int
    let targetMiss: Bool
    let departmentGap: Int
    var id: Int { day }

    func reconciliation() -> String {
        let spent = opening - balance
        let unfunded = desk.shortfall + departmentGap
        return "$\(spent) spent · \(mood)% mood" + (unfunded > 0 ? " · $\(unfunded) unfunded" : "")
    }
}

struct OfficeStatement: Identifiable {
    let office: ShipOffice
    let reports: [OfficeDay]
    var id: ShipOffice { office }

    func entries() -> [(day: Int, line: OfficeReceipt)] {
        reports.compactMap { report in
            report.lines.first { $0.office == office }.map { (report.day, $0) }
        }
    }

    func totals() -> (expense: Int, lost: Int, mood: Int) {
        entries().reduce(into: (expense: 0, lost: 0, mood: 0)) { totals, item in
            totals.expense += item.line.paid
            totals.lost += item.line.quote.cost - item.line.paid
            totals.mood += item.line.effect
        }
    }

    func trend() -> String {
        let records = entries()
        guard let first = records.first, let last = records.last, first.day < last.day else { return "First watch recorded" }
        let delta = last.line.paid - first.line.paid
        let label = delta == 0 ? "Unchanged" : (delta > 0 ? "Up $\(delta)" : "Down $\(-delta)")
        return "\(label) since day \(first.day)"
    }

    static func report(_ history: [OfficeDay], for voyage: WakeVoyage) -> String {
        var lines = [voyage.name, voyage.route.title, "Operations · \(history.count) settled watches"]
        for report in history {
            lines.append("\nDay \(report.day) · Departments $\(report.service) · Extra $\(report.extra)")
            for line in report.lines {
                lines.append("\(line.office.rawValue) — paid $\(line.paid) of $\(line.quote.cost), mood \(line.effect). \(line.quote.summary)")
            }
        }
        lines.append("\nMood effects are before the 0–100 limit. Incident costs are separate.")
        return lines.joined(separator: "\n")
    }
}
