import Foundation

enum GalleySurplus: String, Codable, CaseIterable, Identifiable {
    case measure = "Record leftovers", crew = "Crew mess", late = "Late counter"
    var id: Self { self }

    func crewPortions(from spare: Int, crew: Int) -> Int { self == .crew ? min(spare, max(0, crew) * 2) : 0 }

    func latePortions(from spare: Int, unserved: Int) -> Int {
        self == .late ? min(spare, unserved, 8) : 0
    }

    func handlingCharge(recovered: Int) -> Int { recovered == 0 ? 0 : (recovered + 7) / 8 }
}

struct GalleyMealTicket: Identifiable {
    let meal: GalleyMeal
    let demand: Int
    let waves: [GalleyWave]
    let kitchen: GalleyKitchen
    let served: Int
    let plantServed: Int
    let plantWanted: Int
    let spare: Int
    let crewServed: Int
    let lateServed: Int
    var id: GalleyMeal { meal }

    func shortCovers() -> Int { max(0, demand - served) }

    func plantGap() -> Int { max(0, plantWanted - plantServed) }

    func queueMinutes() -> Int { waves.reduce(0) { $0 + $1.waitTotal } }

    func discardedPortions() -> Int { max(0, spare - crewServed - lateServed) }
}

struct GalleyReceipt: Codable, Equatable, Identifiable {
    let day: Int
    let demand: Int
    let served: Int
    let meanWait: Int
    let plateWaste: Int
    let stockWaste: Int
    let redirected: Int
    let landed: Int
    let charge: Int
    let sentiment: Int
    var id: Int { day }

    func fulfillment() -> Int { demand > 0 ? (served * 100 + demand / 2) / demand : 0 }

    func valid(through last: Int) -> Bool {
        (1...last).contains(day) && (1...500).contains(demand) && (0...demand).contains(served) &&
        (0...30).contains(meanWait) && (0...650).contains(plateWaste) && (0...2000).contains(stockWaste) &&
        (0...180).contains(redirected) && (0...330).contains(landed) && (0...180).contains(charge) && (-4...2).contains(sentiment)
    }

    func watchImpact() -> StationOutcome {
        StationOutcome(cost: charge, mood: sentiment,
                       summary: "Galley served \(served)/\(demand) covers. Mean table wait \(meanWait) min. \(stockWaste) stock units written off.")
    }
}

struct GalleyWatchRun {
    let tickets: [GalleyMealTicket]
    let receipt: GalleyReceipt
    let pantry: GalleyPantry
    let orders: GalleyOrderBook

    func demandGaps() -> [GalleyFood: Int] {
        tickets.flatMap { $0.kitchen.runs }.reduce(into: [:]) { result, run in
            for (food, units) in run.missing { result[food, default: 0] += units }
        }
    }

    func hardestService() -> GalleyMealTicket? {
        tickets.max { lhs, rhs in
            let a = lhs.shortCovers() * 20 + lhs.plantGap() * 3 + lhs.queueMinutes() / max(1,lhs.demand)
            let b = rhs.shortCovers() * 20 + rhs.plantGap() * 3 + rhs.queueMinutes() / max(1,rhs.demand)
            return a < b
        }
    }
}

/// A watch is projected from a value snapshot. Closing consumes the same lots and records the same receipt once.
struct GalleyStation: Codable, Equatable, StationProgram {
    private(set) var closedThrough: Int
    var menus: [GalleyMeal: GalleyMenuCard]
    var pantry: GalleyPantry
    var orders = GalleyOrderBook()
    var hall = GalleyHall()
    var cooking = GalleyCookPlan()
    var surplus: GalleySurplus = .measure
    private(set) var discardedToday = 0
    private(set) var receipts: [GalleyReceipt] = []

    static func initial(_ voyage: WakeVoyage) -> Self {
        Self(closedThrough: voyage.day - 1, menus: Dictionary(uniqueKeysWithValues: GalleyMeal.allCases.map { ($0, .standard($0)) }),
             pantry: .stowOpeningStores(on: voyage.day))
    }

    func validate(for voyage: WakeVoyage) throws {
        guard (1...14).contains(voyage.days), (1...voyage.days).contains(voyage.day),
              closedThrough == (voyage.isComplete ? voyage.day : voyage.day - 1),
              menus.count == GalleyMeal.allCases.count,
              GalleyMeal.allCases.allSatisfy({ menus[$0]?.meal == $0 && menus[$0]?.isValid() == true }),
              hall.isValid(), cooking.isValid(), pantry.validateLots(at: voyage.day),
              orders.validOrders(from: voyage.day, through: voyage.days),
              (0...330).contains(discardedToday), receipts.count <= closedThrough,
              !voyage.isComplete || !receipts.isEmpty,
              receipts.allSatisfy({ $0.valid(through: voyage.days) }) else { throw WakeArchiveFault.invalid }
        let days = receipts.map(\.day)
        if let first = days.first {
            guard first >= 1, days == Array(first...max(first,closedThrough)) && days.last == closedThrough else { throw WakeArchiveFault.invalid }
        }
    }

    func card(_ meal: GalleyMeal) -> GalleyMenuCard { menus[meal] ?? .standard(meal) }

    func availableBeforeService(_ voyage: WakeVoyage) -> GalleyPantry {
        var stock = pantry, orderBook = orders
        _ = orderBook.unload(on: voyage.day, into: &stock)
        return stock
    }

    func requirementSheet(_ voyage: WakeVoyage, appetite: GalleyAppetite = .expected) -> [GalleyFood: Int] {
        GalleyMeal.allCases.reduce(into: [:]) { totals, meal in
            let demand = GalleyManifest.turnout(for: meal, voyage: voyage, appetite: appetite)
            for (food, units) in card(meal).shoppingList(for: demand) { totals[food, default: 0] += units }
        }
    }

    func coverRequirement(_ food: GalleyFood, voyage: WakeVoyage) -> Int {
        let needed = requirementSheet(voyage)[food, default: 0]
        let stored = availableBeforeService(voyage).inventory(on: voyage.day)[food, default: 0]
        return max(0, needed - stored)
    }

    mutating func writeOff(_ lot: Int, units: Int) {
        let removed = pantry.discard(lot, units: min(units, 330 - discardedToday))
        discardedToday += removed
    }

    func simulateMeal(_ meal: GalleyMeal, voyage: WakeVoyage, appetite: GalleyAppetite, pantry: inout GalleyPantry) -> GalleyMealTicket {
        let menu = card(meal)
        let passengers = GalleyManifest.turnout(for: meal, voyage: voyage, appetite: appetite)
        let crew = voyage.allocation(for: .dining).crew
        let waves = hall.schedule(covers: passengers, meal: meal, roomCrew: cooking.roomStaff(from: crew))
        let seated = hall.seated(in: waves)
        var kitchen = GalleyKitchen(plan: cooking, crew: crew)
        kitchen.execute(card: menu, covers: passengers, day: voyage.day, pantry: &pantry)
        let servings = kitchen.servings(card: menu, seated: seated)
        let served = servings.reduce(0) { $0 + $1.1 }
        let plant = servings.reduce(0) { $0 + ($1.0.suits(.plant) ? $1.1 : 0) }
        let spare = kitchen.sparePortions(served: served)
        let late = surplus.latePortions(from: spare, unserved: passengers - served)
        return .init(meal: meal, demand: passengers, waves: waves, kitchen: kitchen, served: served + late,
                     plantServed: plant, plantWanted: GalleyManifest.plantRequests(covers: passengers, voyage: voyage),
                     spare: spare, crewServed: surplus.crewPortions(from: spare, crew: crew), lateServed: late)
    }

    func assessService(fill: Int, wait: Int, plantGap: Int) -> Int {
        var mood: Int
        switch fill { case 97...: mood = 2; case 88...: mood = 1; case 75...: mood = 0; case 60...: mood = -1; default: mood = -3 }
        if wait > 12 { mood -= 1 }
        if plantGap > 12 { mood -= 1 }
        if cooking.finish == .standard && fill >= 88 { mood -= 1 }
        return max(-4, min(2, mood))
    }

    func summarize(_ tickets: [GalleyMealTicket], on day: Int, landing: GalleyLanding, expiry: Int) -> GalleyReceipt {
        let demand = tickets.reduce(0) { $0 + $1.demand }, served = tickets.reduce(0) { $0 + $1.served }
        let seated = tickets.reduce(0) { $0 + hall.seated(in: $1.waves) }
        let meanWait = tickets.reduce(0) { $0 + $1.queueMinutes() } / max(1, seated)
        let redirected = tickets.reduce(0) { $0 + $1.crewServed + $1.lateServed }
        let charge = landing.cost + cooking.equipmentCharge() + surplus.handlingCharge(recovered: redirected)
        return .init(day: day, demand: demand, served: served, meanWait: meanWait,
                     plateWaste: tickets.reduce(0) { $0 + $1.discardedPortions() },
                     stockWaste: expiry + landing.rejected + discardedToday, redirected: redirected, landed: landing.received,
                     charge: min(180, charge), sentiment: assessService(fill: served * 100 / max(1,demand),
                        wait: meanWait, plantGap: tickets.reduce(0) { $0 + $1.plantGap() }))
    }

    func preview(_ voyage: WakeVoyage, appetite: GalleyAppetite = .expected) -> GalleyWatchRun {
        var stock = pantry, book = orders
        let landing = book.unload(on: voyage.day, into: &stock)
        let tickets = GalleyMeal.allCases.map { simulateMeal($0, voyage: voyage, appetite: appetite, pantry: &stock) }
        let expiry = stock.expire(after: voyage.day)
        return .init(tickets: tickets, receipt: summarize(tickets, on: voyage.day, landing: landing, expiry: expiry), pantry: stock, orders: book)
    }

    func outcome(for voyage: WakeVoyage) -> StationOutcome {
        guard !voyage.isComplete, closedThrough == voyage.day - 1 else {
            return StationOutcome(cost: 0, mood: 0, summary: "Galley service has closed.")
        }
        return preview(voyage).receipt.watchImpact()
    }

    mutating func settle(_ projection: GalleyWatchRun) {
        pantry = projection.pantry
        orders = projection.orders
        receipts.append(projection.receipt)
        closedThrough = projection.receipt.day
        discardedToday = 0
    }

    mutating func close(_ voyage: WakeVoyage) {
        guard !voyage.isComplete, closedThrough == voyage.day - 1 else { return }
        settle(preview(voyage))
    }
}
