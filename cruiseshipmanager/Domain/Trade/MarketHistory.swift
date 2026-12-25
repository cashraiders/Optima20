import Foundation

struct RetailLineStats: Identifiable {
    let item: Merchandise
    let entries: [RetailSale]
    var id: Merchandise { item }

    func volume() -> Int {
        entries.reduce(0) { $0 + $1.sold }
    }

    func margin() -> Int {
        entries.reduce(0) { $0 + $1.turnover - $1.basis }
    }

    func unmet() -> Int {
        entries.reduce(0) { $0 + $1.lostSales() }
    }

    func conversion() -> Int {
        let interest = entries.reduce(0) { $0 + $1.requested }
        return volume() * 100 / max(1, interest)
    }

    func effectivePrice() -> Double {
        Double(entries.reduce(0) { $0 + $1.turnover }) / Double(max(1, volume()))
    }

    func availability() -> Int {
        let missing = entries.reduce(0) { $0 + $1.outOfStock }
        let total = entries.reduce(0) { $0 + $1.requested }
        return 100 - missing * 100 / max(1, total)
    }
}

enum RetailSort: String, CaseIterable {
    case earnings = "Margin", demand = "Lost sales", volume = "Volume"

    func lead(_ a: RetailLineStats, _ b: RetailLineStats) -> Bool {
        switch self {
        case .earnings: return a.margin() > b.margin()
        case .demand: return a.unmet() > b.unmet()
        case .volume: return a.volume() > b.volume()
        }
    }
}

struct MarketReport {
    let days: [MarketTally]

    func results() -> Int {
        days.reduce(0) { $0 + $1.profit() }
    }

    func netSales() -> Int {
        days.reduce(0) { $0 + $1.netSales }
    }

    func grossMargin() -> Int {
        let total = netSales()
        let cost = days.reduce(0) { $0 + $1.costOfGoods() }
        return (total - cost) * 100 / max(1, total)
    }

    func rank(_ criterion: RetailSort) -> [RetailLineStats] {
        let grouped = Dictionary(grouping: days.flatMap(\.sales), by: \.item)
        return Merchandise.allCases.map { RetailLineStats(item: $0, entries: grouped[$0] ?? []) }
            .sorted(by: criterion.lead)
    }

    func best() -> MarketTally? {
        days.max { $0.profit() < $1.profit() }
    }

    func cumulative() -> [Int] {
        var running = 0
        return days.map { running += $0.profit(); return running }
    }

    func statement() -> String {
        var lines = ["Boutique results", "Day,Units,Net sales,Basis,Fees,Loss,Profit"]
        for row in days {
            let fees = row.runningCost + row.invoice.charge - row.invoice.goods
            let values = [row.day, row.units, row.netSales, row.costOfGoods(), fees, row.loss, row.profit()]
            lines.append(values.map(String.init).joined(separator: ","))
        }
        lines.append("Trading result $\(results())")
        return lines.joined(separator: "\n")
    }
}
