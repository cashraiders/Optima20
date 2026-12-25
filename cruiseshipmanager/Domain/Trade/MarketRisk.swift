import Foundation

/// A one-day stress test. Vary demand without changing the watch or posting orders.
struct RetailScenarios: Identifiable {
    let plan: MarketPlan
    let label: String
    let runs: [MarketDay]
    var id: String { label }

    static func evaluate(_ shop: MarketStation, audience: [MarketAudience], label: String) -> Self {
        Self(plan: shop.plan, label: label, runs: audience.map { shop.simulate($0) })
    }

    func minimumCash() -> Int {
        runs.map(\.stores.cash).min() ?? 0
    }

    func minimumService() -> Int {
        runs.map { $0.tally.satisfaction() }.min() ?? 0
    }

    func downside() -> Int {
        runs.map { $0.tally.profit() }.min() ?? 0
    }

    func weightedProfit() -> Int {
        guard runs.count == 3 else { return 0 }
        return (runs[0].tally.profit() + 2 * runs[1].tally.profit() + runs[2].tally.profit()) / 4
    }

    func lossProbability() -> Int {
        zip(runs, [25, 50, 25]).reduce(0) { result, pair in
            result + (pair.0.tally.profit() < 0 ? pair.1 : 0)
        }
    }

    func fragileLines() -> [Merchandise] {
        let failures = runs.flatMap(\.tally.sales).filter { $0.queued + $0.outOfStock > 0 }
        let affected = Set(failures.map(\.item))
        return Merchandise.allCases.filter { affected.contains($0) }
    }

    func report() -> String {
        let affected = fragileLines()
        if affected.isEmpty { return "No missed sales under any traffic level." }
        return "At risk · " + affected.map(\.rawValue).joined(separator: ", ")
    }

    func dominates(_ other: Self) -> Bool {
        let profit = weightedProfit(), margin = downside(), cash = minimumCash(), quality = minimumService()
        guard profit >= other.weightedProfit(), margin >= other.downside(),
              cash >= other.minimumCash(), quality >= other.minimumService() else { return false }
        return profit > other.weightedProfit() || margin > other.downside()
            || cash > other.minimumCash() || quality > other.minimumService()
    }

    func change(from baseline: Self) -> String {
        let profit = weightedProfit() - baseline.weightedProfit()
        let cash = minimumCash() - baseline.minimumCash()
        return "$\(profit) expected profit change · $\(cash) worst cash change"
    }
}

enum RetailTolerance: String, CaseIterable {
    case stable = "Protect profit", cash = "Preserve cash", growth = "Maximize return"

    func prefers(_ left: RetailScenarios, _ right: RetailScenarios) -> Bool {
        switch self {
        case .stable:
            if left.downside() != right.downside() { return left.downside() > right.downside() }
        case .cash:
            if left.minimumCash() != right.minimumCash() { return left.minimumCash() > right.minimumCash() }
        case .growth:
            if left.weightedProfit() != right.weightedProfit() { return left.weightedProfit() > right.weightedProfit() }
        }
        if left.minimumService() != right.minimumService() { return left.minimumService() > right.minimumService() }
        return left.weightedProfit() > right.weightedProfit()
    }
}

struct RetailRiskDesk {
    let station: MarketStation
    let audiences: [MarketAudience]

    init(_ station: MarketStation, voyage: WakeVoyage) {
        self.station = station
        audiences = RetailTraffic.allCases.map { MarketAudience(voyage, traffic: $0) }
    }

    func alternatives() -> [RetailScenarios] {
        var list = [RetailScenarios]()
        for supplier in RetailSupplier.allCases {
            for multiplier in [85, 100, 115] {
                for budget in [100, 220, 400] {
                    var copy = station
                    copy.plan.supplier = supplier
                    copy.plan.budget = budget
                    copy.plan.priceFromList(multiplier)
                    let label = "\(supplier.rawValue) · \(multiplier)% list · $\(budget)"
                    list.append(.evaluate(copy, audience: audiences, label: label))
                }
            }
        }
        return list
    }

    func frontier() -> [RetailScenarios] {
        let offers = alternatives()
        return offers.filter { candidate in
            !offers.contains { $0.label != candidate.label && $0.dominates(candidate) }
        }
    }

    func shortlist(_ offers: [RetailScenarios], tolerance: RetailTolerance, floor: Int) -> [RetailScenarios] {
        let qualified = offers.filter { $0.minimumService() >= floor && $0.minimumCash() >= 0 }
        return qualified.sorted(by: tolerance.prefers)
    }

    func cashGap(in offers: [RetailScenarios], floor: Int) -> String {
        let acceptable = offers.filter { $0.minimumService() >= floor }
        if let best = acceptable.map({ $0.minimumCash() }).max() {
            return "The best qualifying plan still needs $\(-best) in trading cash."
        }
        let maximum = offers.map { $0.minimumService() }.max() ?? 0
        return "Highest achievable minimum satisfaction is \(maximum)%. Lower the threshold or adjust your shelf plan."
    }
}

extension MarketPlan {
    mutating func priceFromList(_ percent: Int) {
        for i in displays.indices {
            let limits = displays[i].allowedPrices()
            let suggested = (displays[i].item.list * percent + 50) / 100
            displays[i].price = max(limits.lowerBound, min(limits.upperBound, suggested))
        }
    }
}

extension MarketTally {
    func breakEvenVolume() -> Int? {
        let contribution = netSales - costOfGoods() - wrapped
        let fixed = runningCost - wrapped + invoice.charge - invoice.goods + loss
        guard contribution > 0 else { return nil }
        return (fixed * units + contribution - 1) / contribution
    }

    func concentration() -> Int {
        let peak = sales.map(\.turnover).max() ?? 0
        return 100 * peak / max(1, gross)
    }

    func operatingLeverage() -> String {
        guard let required = breakEvenVolume() else { return "No positive contribution per unit." }
        let difference = units - required
        return difference < 0 ? "\(-difference) more units to break even." : "\(difference) units above break-even."
    }
}
