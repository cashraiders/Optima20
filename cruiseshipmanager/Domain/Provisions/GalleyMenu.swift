import Foundation

enum GalleyAppetite: String, Codable, CaseIterable, Identifiable {
    case light = "Light turnout", expected = "Expected turnout", busy = "Busy turnout"
    var id: Self { self }
    var factor: Int { switch self { case .light: 85; case .expected: 100; case .busy: 118 } }
}

struct GalleyMenuCard: Codable, Equatable {
    let meal: GalleyMeal
    var main: GalleyDish
    var alternative: GalleyDish
    var alternativePercent: Int
    var sparePans: Int

    static func standard(_ meal: GalleyMeal) -> Self {
        switch meal {
        case .breakfast: Self(meal: meal, main: .porridge, alternative: .yogurt, alternativePercent: 25, sparePans: 0)
        case .lunch: Self(meal: meal, main: .bowls, alternative: .salad, alternativePercent: 25, sparePans: 0)
        case .supper: Self(meal: meal, main: .pilaf, alternative: .roast, alternativePercent: 25, sparePans: 0)
        }
    }

    func isValid() -> Bool {
        main != alternative && main.meal == meal && alternative.meal == meal &&
        [0,25,50,75].contains(alternativePercent) && (0...3).contains(sparePans)
    }

    func platedSplit(for covers: Int) -> [(GalleyDish, Int)] {
        let alternativeCovers = (max(0, covers) * alternativePercent + 50) / 100
        return [(main, max(0, covers) - alternativeCovers), (alternative, alternativeCovers)]
    }

    func cookList(for covers: Int) -> [(GalleyDish, Int)] {
        guard covers > 0 else { return [] }
        return platedSplit(for: covers).compactMap { dish, count in
            guard count > 0 else { return nil }
            return (dish, GalleyClock.batches(count) + (dish == main ? sparePans : 0))
        }
    }

    func shoppingList(for covers: Int) -> [GalleyFood: Int] {
        cookList(for: covers).reduce(into: [:]) { totals, course in
            for (food, units) in course.0.units(for: course.1) { totals[food, default: 0] += units }
        }
    }

    func dietCovers(_ diet: GalleyDiet, covers: Int) -> Int {
        platedSplit(for: covers).reduce(0) { $0 + ($1.0.suits(diet) ? $1.1 : 0) }
    }

    mutating func chooseMain(_ dish: GalleyDish) {
        guard dish.meal == meal else { return }
        if alternative == dish { alternative = main }
        main = dish
    }

    mutating func chooseAlternative(_ dish: GalleyDish) {
        guard dish.meal == meal else { return }
        if main == dish { main = alternative }
        alternative = dish
    }

    mutating func reverseServiceMix() {
        let previous = main
        main = alternative
        alternative = previous
    }

    func rankReplacements(diet: GalleyDiet, stock: [GalleyFood: Int], covers: Int) -> [GalleyDish] {
        let demand = GalleyClock.batches(platedSplit(for: covers)[0].1)
        return GalleyDish.choices(for: meal, diet: diet).sorted { left, right in
            let a = left.missingUnits(for: demand, using: stock).values.reduce(0,+)
            let b = right.missingUnits(for: demand, using: stock).values.reduce(0,+)
            return (a, left.batchMinutes, left.rawValue) < (b, right.batchMinutes, right.rawValue)
        }
    }
}

enum GalleyArrivals: String, Codable, CaseIterable, Identifiable {
    case early = "Front-loaded", balanced = "Even waves", late = "Late arrivals"
    var id: Self { self }
    func divide(covers: Int, sittings: Int) -> [Int] {
        guard sittings > 0 else { return [] }
        let weights = (0..<sittings).map { i in self == .balanced ? 2 : (self == .early ? sittings - i : i + 1) }
        let sum = weights.reduce(0,+)
        var counts = weights.map { covers * $0 / sum }
        for i in 0..<(covers - counts.reduce(0,+)) { counts[i] += 1 }
        return counts
    }
}

enum GalleyRoomLayout: String, Codable, CaseIterable, Identifiable {
    case pairs = "Pairs", mixed = "Mixed tables", long = "Communal"
    var id: Self { self }
    var seats: Int { switch self { case .pairs: 2; case .mixed: 4; case .long: 6 } }
    var diningMinutes: Int { switch self { case .pairs: 25; case .mixed: 35; case .long: 45 } }
}

struct GalleyWave: Identifiable {
    let id: Int
    let arrival: Int
    let arrivals: Int
    let served: Int
    let waitTotal: Int
    let longest: Int
    var meanWait: Int { served == 0 ? 0 : (waitTotal + served / 2) / served }
}

struct GalleyHall: Codable, Equatable {
    var tables = 12
    var sittings = 2
    var interval = 25
    var layout: GalleyRoomLayout = .mixed
    var arrivals: GalleyArrivals = .balanced

    func isValid() -> Bool {
        (6...18).contains(tables) && (1...3).contains(sittings) && (15...45).contains(interval) && interval.isMultiple(of: 5)
    }

    func seatsPerWave() -> Int { tables * layout.seats }

    func serviceCycle(roomCrew: Int) -> Int {
        layout.diningMinutes + max(3, 10 - max(0, roomCrew))
    }

    /// A table can be reseated only after the previous group dines and the room team turns it over.
    func schedule(covers: Int, meal: GalleyMeal, roomCrew: Int) -> [GalleyWave] {
        let openTables = roomCrew == 0 ? max(1, tables / 2) : tables
        var nextFree = Array(repeating: meal.clock, count: openTables)
        return arrivals.divide(covers: covers, sittings: sittings).enumerated().map { wave, count in
            let arrival = meal.clock + wave * interval
            var remaining = count, waitTotal = 0, longest = 0
            while remaining > 0, let index = nextFree.indices.min(by: { nextFree[$0] < nextFree[$1] }) {
                let ready = max(arrival, nextFree[index])
                let wait = ready - arrival
                guard wait <= 30, ready < meal.clock + 90 else { break }
                let group = min(layout.seats, remaining)
                remaining -= group
                waitTotal += wait * group
                longest = max(longest, wait)
                nextFree[index] = ready + serviceCycle(roomCrew: roomCrew)
            }
            return GalleyWave(id: wave, arrival: arrival, arrivals: count, served: count - remaining, waitTotal: waitTotal, longest: longest)
        }
    }

    func seated(in waves: [GalleyWave]) -> Int { waves.reduce(0) { $0 + $1.served } }

    func weightedWait(in waves: [GalleyWave]) -> Int {
        let seated = seated(in: waves)
        return seated > 0 ? (waves.reduce(0) { $0 + $1.waitTotal } + seated / 2) / seated : 0
    }

    func recommendTables(covers: Int, meal: GalleyMeal, roomCrew: Int) -> Int {
        for size in 6...18 {
            var trial = self
            trial.tables = size
            let waves = trial.schedule(covers: covers, meal: meal, roomCrew: roomCrew)
            if seated(in: waves) == covers, weightedWait(in: waves) <= 8 { return size }
        }
        return 18
    }
}

enum GalleyManifest {
    static func passengers(_ voyage: WakeVoyage) -> Int {
        HotelManifest().totalGuests(voyage)
    }

    static func turnout(for meal: GalleyMeal, voyage: WakeVoyage, appetite: GalleyAppetite) -> Int {
        var share: Int
        switch meal { case .breakfast: share = 87; case .lunch: share = 75; case .supper: share = 98 }
        if voyage.day == 1 && meal == .breakfast { share -= 18 }
        if voyage.day == voyage.days && meal == .supper { share -= 24 }
        if voyage.isPortCall(day: voyage.day) && meal == .lunch { share -= 14 }
        let aboard = passengers(voyage)
        let attending = min(aboard, (aboard * share * appetite.factor + 5000) / 10000)
        guard meal == .breakfast, let hotel = voyage.hotel else { return attending }
        let delivered = hotel.breakfast.dispatch(voyage, manifest: hotel.manifest).total
        return max(0, attending - delivered)
    }

    static func plantRequests(covers: Int, voyage: WakeVoyage) -> Int {
        let ratio = 12 + Int(voyage.replaySeed % 11)
        return (covers * ratio + 99) / 100
    }
}
