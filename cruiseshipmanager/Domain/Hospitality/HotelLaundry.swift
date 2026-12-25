import Foundation

enum HotelWash: String, Codable, CaseIterable, Identifiable {
    case eco = "Cool cycle", regular = "Mixed linen", hot = "Hot wash"
    var id: Self { self }

    var batchSize: Int {
        switch self { case .eco: 5; case .regular: 7; case .hot: 6 }
    }
    var batchCost: Int {
        switch self { case .eco: 3; case .regular: 5; case .hot: 7 }
    }
}

enum HotelDry: String, Codable, CaseIterable, Identifiable {
    case rack = "Airing racks", drum = "Drying drum", combined = "Racks and drum"
    var id: Self { self }
}

struct HotelLinenRun: Equatable {
    let washed: Int
    let dried: Int
    let kitsOnShelf: Int
    let expense: Int
}

struct HotelLaundry: Codable, Equatable {
    static let inventory = 48
    private(set) var shelf: Int
    private(set) var basket: Int
    private(set) var damp: Int
    var cycle: HotelWash = .regular
    var drying: HotelDry = .drum
    private(set) var batches = 1

    static func board(_ voyage: WakeVoyage) -> Self {
        let ready = 16 + HotelSequence.sample(voyage, day: voyage.day, stream: 90, count: 8)
        let damp = 7 + HotelSequence.sample(voyage, day: voyage.day, stream: 91, count: 4)
        return Self(shelf: ready, basket: inventory - ready - damp, damp: damp)
    }

    func machineLimit(_ voyage: WakeVoyage) -> Int {
        let crew = voyage.allocation(for: .crew).crew
        let cabins = voyage.allocation(for: .cabins).budget
        return min(4, 1 + crew / 3 + cabins / 1_000)
    }

    mutating func setBatches(_ count: Int, voyage: WakeVoyage) -> Bool {
        guard (0...machineLimit(voyage)).contains(count), batches != count else { return false }
        batches = count
        return true
    }

    func dryingCapacity(_ voyage: WakeVoyage) -> Int {
        let crew = voyage.allocation(for: .crew).crew
        let deckAir = voyage.route == .nordic ? 4 : 7
        switch drying {
        case .rack: return deckAir
        case .drum: return 5 + crew
        case .combined: return deckAir + 4 + crew
        }
    }

    func washCapacity(_ voyage: WakeVoyage) -> Int {
        min(batches, machineLimit(voyage)) * cycle.batchSize
    }

    func runSheet(_ voyage: WakeVoyage) -> HotelLinenRun {
        let washed = min(basket, washCapacity(voyage))
        let dried = min(damp, dryingCapacity(voyage))
        let paidLoads = (washed + cycle.batchSize - 1) / cycle.batchSize
        let power = drying == .rack ? 0 : (dried + 2) / 3
        return HotelLinenRun(washed: washed, dried: dried, kitsOnShelf: shelf + dried,
                             expense: paidLoads * cycle.batchCost + power)
    }

    func shortfall(for target: Int, voyage: WakeVoyage) -> Int {
        max(0, target - runSheet(voyage).kitsOnShelf)
    }

    func nextBasket(issued kits: Int, voyage: WakeVoyage) -> Int {
        let plan = runSheet(voyage)
        return basket - plan.washed + min(max(kits, 0), plan.kitsOnShelf)
    }

    func suggestedBatches(neededTomorrow: Int, voyage: WakeVoyage) -> Int {
        let shortage = max(0, neededTomorrow - (damp - runSheet(voyage).dried))
        let available = min(shortage, basket)
        return min(machineLimit(voyage), (available + cycle.batchSize - 1) / cycle.batchSize)
    }

    mutating func settle(_ plan: HotelLinenRun, issued: Int) {
        let issued = min(plan.kitsOnShelf, max(0, issued))
        shelf = plan.kitsOnShelf - issued
        damp += plan.washed - plan.dried
        basket += issued - plan.washed
    }

    func checkInventory() throws {
        guard [shelf, damp, basket].allSatisfy({ (0...Self.inventory).contains($0) }),
              shelf + damp + basket == Self.inventory, (0...4).contains(batches) else { throw WakeArchiveFault.invalid }
    }
}

struct HotelCabinRun: Equatable {
    let finished: [HotelCabin: Int]
    let minutesUsed: Int
    let kitsUsed: Int
    let expense: Int
    var roomsServiced: Int { finished.values.reduce(0, +) }
}

struct HotelHousekeeping: Codable, Equatable {
    private(set) var queue: [HotelCabin: Int]
    private(set) var upgradesToday = 0
    var priority: HotelDeckChoice = .pressure
    var service: HotelCleaning = .standard
    private(set) var overtime = 0

    static func board(_ voyage: WakeVoyage, manifest: HotelManifest) -> Self {
        var queue: [HotelCabin: Int] = [:]
        for (index, grade) in HotelCabin.allCases.enumerated() {
            let demand = 2 + HotelSequence.sample(voyage, day: voyage.day, stream: 230 + index, count: 4)
            queue[grade] = min(manifest.berths(grade, voyage: voyage), demand)
        }
        return Self(queue: queue)
    }

    func pending(_ grade: HotelCabin) -> Int { queue[grade] ?? 0 }

    func crewMinutes(_ voyage: WakeVoyage) -> Int {
        let staff = voyage.allocation(for: .cabins)
        guard staff.crew > 0 else { return 0 }
        return staff.crew * 15 + min(45, staff.budget / 22) + overtime * 20
    }

    mutating func setOvertime(_ blocks: Int, voyage: WakeVoyage) -> Bool {
        guard (0...2).contains(blocks), blocks == 0 || voyage.allocation(for: .cabins).crew > 0,
              overtime != blocks else { return false }
        overtime = blocks
        return true
    }

    func gradingOrder() -> [HotelCabin] {
        switch priority {
        case .insideFirst: return [.inside, .ocean, .balcony]
        case .oceanFirst: return [.ocean, .balcony, .inside]
        case .balconyFirst: return [.balcony, .ocean, .inside]
        case .pressure:
            return HotelCabin.allCases.sorted {
                pending($0) == pending($1) ? $0.cleaningMinutes < $1.cleaningMinutes : pending($0) > pending($1)
            }
        }
    }

    func roomsReadyForMove(_ grade: HotelCabin, manifest: HotelManifest, voyage: WakeVoyage) -> Int {
        let vacancies = manifest.spareRooms(grade, voyage: voyage)
        // The outstanding service list includes occupied cabins. Vacant cabins go last.
        let dirtyVacancies = max(0, pending(grade) - manifest.occupied(grade, voyage: voyage))
        return max(0, vacancies - dirtyVacancies)
    }

    func mayUpgrade(_ party: HotelParty, from grade: HotelCabin, manifest: HotelManifest, voyage: WakeVoyage) -> Bool {
        guard let next = grade.nextGrade, upgradesToday < 2 else { return false }
        return manifest.assigned(party, to: grade, voyage: voyage) > 0 &&
            roomsReadyForMove(next, manifest: manifest, voyage: voyage) > 0
    }

    mutating func recordVacancy(_ grade: HotelCabin, capacity: Int) {
        queue[grade] = min(capacity, pending(grade) + 1)
        upgradesToday += 1
    }

    func cleaningPlan(_ voyage: WakeVoyage, linen: Int) -> HotelCabinRun {
        let available = crewMinutes(voyage)
        var minutes = available
        var kits = linen
        var finished: [HotelCabin: Int] = [:]
        for grade in gradingOrder() {
            let units = min(pending(grade), minutes / service.workMinutes(in: grade), kits / service.linenKits)
            finished[grade] = units
            minutes -= units * service.workMinutes(in: grade)
            kits -= units * service.linenKits
        }
        return HotelCabinRun(finished: finished, minutesUsed: available - minutes, kitsUsed: linen - kits,
                             expense: overtime * 7 + upgradesToday * 4 + (service == .deep ? (linen - kits) / 2 : 0))
    }

    func remaining(after plan: HotelCabinRun, grade: HotelCabin) -> Int {
        pending(grade) - (plan.finished[grade] ?? 0)
    }

    func serviceRatio(after plan: HotelCabinRun) -> Int {
        let total = queue.values.reduce(0, +)
        return total == 0 ? 100 : plan.roomsServiced * 100 / total
    }

    func nextRequests(_ grade: HotelCabin, after day: Int, voyage: WakeVoyage, manifest: HotelManifest) -> Int {
        let column = HotelCabin.allCases.firstIndex(of: grade) ?? 0
        let arrivals = day + 1 == voyage.days ? 2 : 0
        return manifest.occupied(grade, voyage: voyage) / 5 + arrivals +
            HotelSequence.sample(voyage, day: day + 1, stream: 290 + column, count: 3)
    }

    mutating func roll(_ plan: HotelCabinRun, voyage: WakeVoyage, manifest: HotelManifest) {
        for grade in HotelCabin.allCases {
            let next = voyage.day < voyage.days ? nextRequests(grade, after: voyage.day, voyage: voyage, manifest: manifest) : 0
            queue[grade] = min(manifest.berths(grade, voyage: voyage), remaining(after: plan, grade: grade) + next)
        }
        overtime = 0
        upgradesToday = 0
    }

    func checkCabins(_ voyage: WakeVoyage, manifest: HotelManifest) throws {
        guard Set(queue.keys) == Set(HotelCabin.allCases), (0...2).contains(upgradesToday), (0...2).contains(overtime),
              HotelCabin.allCases.allSatisfy({ (0...manifest.berths($0, voyage: voyage)).contains(pending($0)) })
        else { throw WakeArchiveFault.invalid }
    }
}
