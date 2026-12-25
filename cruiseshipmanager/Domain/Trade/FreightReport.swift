import Foundation

struct FreightResults {
    let rows: [FreightReceipt]

    func income() -> Int {
        rows.reduce(0) { $0 + $1.gross() }
    }

    func expense() -> Int {
        rows.reduce(0) { $0 + $1.cost() }
    }

    func tradingResult() -> Int { income() - expense() }

    func storageExpense() -> Int {
        rows.reduce(0) { $0 + $1.storage }
    }

    func craneExpense() -> Int {
        rows.reduce(0) { $0 + $1.shift.hire($1.plan) }
    }

    func totalDamages() -> Int {
        rows.reduce(0) { $0 + $1.losses() }
    }

    func shipFee() -> Int {
        rows.reduce(0) { $0 + $1.quote().cost }
    }

    func guestEffect() -> Int {
        rows.reduce(0) { $0 + $1.passengerEffect() }
    }

    func deliveries(_ action: FreightAction) -> Int {
        rows.reduce(0) { $0 + $1.count(action) }
    }

    func punctuality() -> Int? {
        let exact = deliveries(.discharge)
        let total = exact + deliveries(.relay) + deliveries(.returned)
        return total > 0 ? 100 * exact / total : nil
    }

    func utilization() -> Int {
        let total = rows.reduce(0) { $0 + $1.shift.liftLimit($1.plan) }
        return rows.reduce(0) { $0 + $1.minutes() } * 100 / max(1, total)
    }

    func peak() -> FreightReceipt? {
        rows.max { $0.occupancy < $1.occupancy }
    }

    func exceptions() -> [FreightReceipt] {
        rows.filter { $0.bottleneck() != nil || $0.losses() > 0 }
    }

    func matching(_ kind: FreightKind) -> [FreightMove] {
        rows.flatMap(\.moves).filter { $0.contract.kind == kind }
    }

    func trace(_ id: Int) -> [FreightEvent] {
        rows.compactMap { row in
            guard let match = row.moves.first(where: { $0.id == id }) else { return nil }
            return FreightEvent(day: row.day, move: match)
        }
    }

    func contracts(_ kind: FreightKind) -> [FreightContract] {
        var seen = Set<Int>()
        return matching(kind).compactMap { seen.insert($0.id).inserted ? $0.contract : nil }
    }

    func statement() -> String {
        var text = ["Freight ledger", "Day,Loaded,Delivered,Relayed,Revenue,Costs,Result,Standing"]
        for row in rows {
            let fields = [row.day, row.count(.boarded), row.count(.discharge), row.count(.relay),
                          row.gross(), row.cost(), row.net(), row.standing]
            text.append(fields.map(String.init).joined(separator: ","))
        }
        text.append("Trading result $\(tradingResult())")
        return text.joined(separator: "\n")
    }
}

struct FreightEvent: Identifiable {
    let day: Int
    let move: FreightMove
    var id: Int { day }
}

struct FreightScenario: Identifiable {
    let plan: FreightPlan
    let report: FreightResults
    var id: String { plan.priority.rawValue + (plan.extended ? " · Extended" : " · Standard") }

    func better(_ other: Self) -> Bool {
        let a = report.deliveries(.discharge), b = other.report.deliveries(.discharge)
        if a != b { return a > b }
        return report.tradingResult() > other.report.tradingResult()
    }

    func costChange(from baseline: FreightResults) -> String {
        let feeChange = report.shipFee() - baseline.shipFee()
        let deliveries = report.deliveries(.discharge) - baseline.deliveries(.discharge)
        return "\(deliveries) on-time change · $\(feeChange) fee change"
    }

    static func compare(_ station: FreightStation, voyage: WakeVoyage) -> [Self] {
        station.plan.permutations().map {
            Self(plan: $0, report: station.project(voyage, plan: $0))
        }.sorted { $0.better($1) }
    }
}
