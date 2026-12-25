import Foundation

struct GalleyShortfall: Identifiable {
    let food: GalleyFood
    let day: Int
    let units: Int
    var id: GalleyFood { food }
}

struct GalleyOutlook {
    let watches: [GalleyWatchRun]
    let start: Int
    let openingPantry: GalleyPantry
    let openingOrders: GalleyOrderBook

    static func project(_ station: GalleyStation, voyage: WakeVoyage, days: Int, appetite: GalleyAppetite) -> Self {
        guard !voyage.isComplete, days > 0 else { return .init(watches: [], start: voyage.day, openingPantry: station.pantry, openingOrders: station.orders) }
        var copy = station, clock = voyage
        var results: [GalleyWatchRun] = []
        let end = min(voyage.days, voyage.day + min(days, 4) - 1)
        for day in voyage.day...end {
            if day > clock.day { clock.openNextWatch() }
            let run = copy.preview(clock, appetite: appetite)
            results.append(run)
            copy.settle(run)
        }
        return .init(watches: results, start: voyage.day, openingPantry: station.pantry, openingOrders: station.orders)
    }

    /// New bookings land after existing tickets. Reserve space for confirmed freight first.
    func receivingRoom(for food: GalleyFood, day: Int) -> Int {
        let offset = day - start
        guard watches.indices.contains(offset) else { return 0 }
        var pantry = offset == 0 ? openingPantry : watches[offset - 1].pantry
        var orders = offset == 0 ? openingOrders : watches[offset - 1].orders
        _ = orders.unload(on: day, into: &pantry)
        return pantry.remainingRoom(in: food.home)
    }

    func shortages() -> [GalleyShortfall] {
        let gaps = watches.map { $0.demandGaps() }
        return GalleyFood.allCases.compactMap { food -> GalleyShortfall? in
            guard let first = gaps.firstIndex(where: { $0[food, default: 0] > 0 }) else { return nil }
            return .init(food: food, day: start + first, units: gaps.reduce(0) { $0 + $1[food, default: 0] })
        }.sorted { ($0.day, -$0.units, $0.food.rawValue) < ($1.day, -$1.units, $1.food.rawValue) }
    }

    func mealsAtRisk() -> Int {
        watches.flatMap(\.tickets).filter { $0.shortCovers() > 0 }.count
    }

    func stockAtHorizon(_ food: GalleyFood) -> Int {
        guard let last = watches.last else { return 0 }
        return last.pantry.inventory(on: last.receipt.day + 1)[food, default: 0]
    }

    func lowestFill() -> GalleyReceipt? {
        watches.map(\.receipt).min { ($0.fulfillment(), $0.day) < ($1.fulfillment(), $1.day) }
    }
}

struct GalleyRestockSuggestion {
    let food: GalleyFood
    let cases: Int
    let carrier: GalleyCarrier
    let needDay: Int

    func cost() -> Int { carrier.quotation(for: food, cases: cases) }

    static func firstFeasible(outlook: GalleyOutlook, book: GalleyOrderBook, day: Int, end: Int) -> Self? {
        for gap in outlook.shortages() {
            for count in stride(from: min(4,(gap.units + 5) / 6), through: 1, by: -1) {
                let offers = book.compareCarriers(food: gap.food, cases: count, day: day, end: end)
                if let carrier = offers.first(where: {
                    let arrival = $0.due(after: day)
                    return arrival <= gap.day && gap.day < arrival + gap.food.shelfDays
                        && outlook.receivingRoom(for: gap.food, day: arrival) >= count * 6
                }) {
                    return .init(food: gap.food, cases: count, carrier: carrier, needDay: gap.day)
                }
            }
        }
        return nil
    }
}

struct GalleyTrend {
    let receipts: [GalleyReceipt]

    func totals() -> (covers: Int, orders: Int, expenses: Int) {
        receipts.reduce((0,0,0)) { ($0.0 + $1.served, $0.1 + $1.demand, $0.2 + $1.charge) }
    }

    func costPerCover() -> Double? {
        let count = totals()
        return count.covers == 0 ? nil : Double(count.expenses) / Double(count.covers)
    }

    func largestWriteOff() -> GalleyReceipt? {
        receipts.filter { $0.stockWaste > 0 }.max { $0.stockWaste < $1.stockWaste }
    }

    func latestChange() -> Int? {
        guard receipts.count >= 2 else { return nil }
        return receipts[receipts.count - 1].fulfillment() - receipts[receipts.count - 2].fulfillment()
    }

    func wasteTotals() -> (plates: Int, stock: Int, recovered: Int) {
        receipts.reduce((0,0,0)) { ($0.0 + $1.plateWaste, $0.1 + $1.stockWaste, $0.2 + $1.redirected) }
    }
}

extension GalleyStation {
    func allocateRange(for meal: GalleyMeal, voyage: WakeVoyage) -> [GalleyRig: Int] {
        let covers = GalleyManifest.turnout(for: meal, voyage: voyage, appetite: .expected)
        return card(meal).cookList(for: covers).reduce(into: [:]) { result, job in
            result[job.0.rig, default: 0] += job.0.batchMinutes * job.1
        }
    }

    /// Compare complete watches: assigning an extra line is useful only when it increases plated covers.
    func recommendedExtraLine(voyage: WakeVoyage) -> GalleyRig? {
        var baseline = self
        baseline.cooking.extraLine = nil
        var best = baseline.preview(voyage).receipt.served
        var selection: GalleyRig?
        for rig in GalleyRig.allCases {
            baseline.cooking.extraLine = rig
            let served = baseline.preview(voyage).receipt.served
            if served > best { best = served; selection = rig }
        }
        return selection
    }

    func crewTrials(voyage: WakeVoyage) -> [(hands: Int, served: Int, wait: Int)] {
        let maximum = min(4, voyage.allocation(for: .dining).crew)
        return (0...max(0,maximum)).map { staff in
            var trial = self
            trial.cooking.roomHands = staff
            let receipt = trial.preview(voyage).receipt
            return (staff, receipt.served, receipt.meanWait)
        }
    }

    mutating func confirmSuggestion(_ suggestion: GalleyRestockSuggestion, voyage: WakeVoyage) -> Bool {
        guard suggestion.carrier.due(after: voyage.day) <= suggestion.needDay else { return false }
        return orders.book(food: suggestion.food, cases: suggestion.cases, carrier: suggestion.carrier, day: voyage.day, end: voyage.days)
    }

    func compareMenu(_ dish: GalleyDish, voyage: WakeVoyage) -> (served: Int, waste: Int) {
        var trial = self
        trial.menus[dish.meal]?.chooseMain(dish)
        let result = trial.preview(voyage).receipt
        return (result.served,result.plateWaste)
    }
}
