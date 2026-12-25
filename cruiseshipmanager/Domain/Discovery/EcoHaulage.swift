import Foundation

/// Preserve the projected ship inputs while comparing pickup timetables. Each alternative
/// reruns the circular workshop, so missed loads can supply later batches.
struct EcoHaulage {
    let source: EcoStation
    var watches: [EcoInputs] = []

    init(_ station: EcoStation, voyage: WakeVoyage) {
        source = station
        var walk = voyage
        walk.eco = station
        while !walk.isComplete && !Task.isCancelled {
            watches.append(EcoInputs(walk))
            walk.projectDay(walk.forecast)
        }
    }

    func windows() -> [Int] {
        watches.filter { $0.shoreWindow() > 30 }.map(\.port.day)
    }

    func calendars(limit: Int, requireLast: Bool) -> [Set<Int>] {
        let stops = windows()
        let compulsory = requireLast ? stops.last : nil
        var partial: [Set<Int>] = [[]]
        for day in stops {
            let extended = partial.filter { $0.count < limit }.map { $0.union([day]) }
            if day == compulsory { partial = extended } else { partial += extended }
        }
        return partial
    }

    func simulate(_ freight: EcoFreight) -> EcoContract {
        var order = source.order
        order.freight = freight
        var rows: [EcoRecord] = []
        for facts in watches {
            let previous = rows.last ?? source.log.last
            rows.append(order.commission(facts, previous: previous).record)
        }
        return EcoContract(terms: freight, rows: rows)
    }

    func offered(_ vendor: EcoVendor, days: Set<Int>) -> EcoFreight {
        var option = source.order.freight
        option.vendor = vendor
        option.pickup = .selected
        option.dates = days
        return option
    }

    func compare(_ request: EcoRouteRequest) -> [EcoContract] {
        var winners: [EcoContract] = []
        let schedules = calendars(limit: request.limit, requireLast: request.finalCall)
        for vendor in EcoVendor.allCases {
            var leader: EcoContract?
            for dates in schedules {
                if Task.isCancelled { return [] }
                let candidate = simulate(offered(vendor, days: dates))
                if let current = leader, !request.prefers(candidate, current) { continue }
                leader = candidate
            }
            if let leader { winners.append(leader) }
        }
        return winners.sorted(by: request.prefers)
    }

    func disruption(_ option: EcoContract) -> EcoContract? {
        guard let critical = option.heaviestCall() else { return nil }
        var dates = option.terms.dates
        dates.remove(critical.day)
        return simulate(offered(option.terms.vendor, days: dates))
    }

    func spareWindow(_ option: EcoContract) -> Int? {
        guard let critical = option.heaviestCall() else { return nil }
        return windows().first { $0 > critical.day && !option.terms.dates.contains($0) }
    }
}

struct EcoContract: Identifiable {
    let terms: EcoFreight
    let rows: [EcoRecord]
    var id: EcoVendor { terms.vendor }

    func invoice() -> Int {
        rows.reduce(0) { $0 + $1.charge }
    }

    func peak() -> Int {
        rows.map { $0.volume() }.max() ?? 0
    }

    func breaches() -> Int {
        rows.filter { $0.volume() > EcoRecord.storage }.count
    }

    func disposed() -> Int {
        rows.reduce(0) { $0 + $1.transferLoss() }
    }

    func recovered() -> Int {
        rows.reduce(0) { $0 + $1.recovered() }
    }

    func heaviestCall() -> EcoRecord? {
        rows.filter { $0.loaded() > 0 }.max { $0.loaded() < $1.loaded() }
    }

    func emissions() -> Int {
        rows.reduce(0) { $0 + $1.carbon.net }
    }

    func remaining() -> Int {
        rows.last?.flows.reduce(0) { $0 + $1.end } ?? 0
    }

    func loadFactor() -> Int {
        let maximum = terms.trucks * 600 * terms.dates.count
        return rows.reduce(0) { $0 + $1.loaded() } * 100 / max(1, maximum)
    }

    func daysText() -> String {
        if terms.dates.isEmpty { return "No dispatches" }
        return "Pickup days " + terms.dates.sorted().map(String.init).joined(separator: ", ")
    }

    func difference(_ original: EcoContract) -> String {
        let amount = invoice() - original.invoice()
        let days = breaches() - original.breaches()
        return "\(amount >= 0 ? "+" : "")\(amount) USD · \(days >= 0 ? "+" : "")\(days) overflow days"
    }

    func risk(_ disruption: Self) -> String {
        guard let call = heaviestCall() else { return "No loads to stress." }
        let impact = disruption.remaining() - remaining()
        return "Missing day \(call.day) leaves \(impact >= 0 ? "+" : "")\(impact) kg at arrival and \(disruption.breaches()) total overflow days."
    }
}

struct EcoRouteRequest: Equatable {
    var limit = 3
    var finalCall = true
    var goal = EcoGoal.space

    func rank(_ option: EcoContract) -> Int {
        switch goal {
        case .frugal: return option.invoice()
        case .space: return option.peak()
        case .workshop: return option.disposed() - option.recovered()
        case .low: return option.emissions()
        }
    }

    func prefers(_ a: EcoContract, _ b: EcoContract) -> Bool {
        let lhs = (a.breaches(), a.remaining(), rank(a), a.invoice(), a.terms.dates.count)
        let rhs = (b.breaches(), b.remaining(), rank(b), b.invoice(), b.terms.dates.count)
        return lhs < rhs
    }
}
