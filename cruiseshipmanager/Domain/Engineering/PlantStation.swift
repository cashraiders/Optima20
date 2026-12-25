import Foundation

/// Local engineering orders and accumulated meter readings. A preview uses exactly the settlement calculation.
struct PlantStation: Codable, Equatable, StationProgram {
    let enteredDay: Int
    var grid = PlantGrid()
    var water = PlantWater()
    var climate = PlantClimate()
    var fuel = PlantFuel()
    var environment = PlantEnvironmental()
    var workshop: PlantWorkshop
    var log: [PlantWatchRecord] = []

    static func initial(_ voyage: WakeVoyage) -> PlantStation {
        PlantStation(enteredDay: voyage.day, workshop: .commissioned(seed: voyage.replaySeed))
    }

    func validate(for voyage: WakeVoyage) throws {
        guard (3...14).contains(voyage.days), (1...voyage.days).contains(voyage.day),
              (1...voyage.day).contains(enteredDay), log.count <= 14,
              log.count == voyage.day - enteredDay + (voyage.isComplete ? 1 : 0) else { throw WakeArchiveFault.invalid }
        try grid.validate()
        try water.validate()
        try climate.validate()
        try fuel.validate()
        try environment.validate()
        try workshop.validate(days: voyage.days)
        for (index, record) in log.enumerated() {
            guard record.day == enteredDay + index else { throw WakeArchiveFault.invalid }
            try record.checkBounds()
        }
        guard fuel.totalMiles == log.reduce(0, { $0 + $1.miles }) else { throw WakeArchiveFault.invalid }
    }

    func circuitRequests(_ context: PlantConditions, offline: Set<PlantMachine>) -> [PlantCircuit: Int] {
        var requests = Dictionary(uniqueKeysWithValues: PlantCircuit.allCases.map { ($0, context.hotelDemand($0)) })
        let waterAvailable = !offline.contains(.freshMaker) && workshop.performance(of: .freshMaker) > 0
        requests[.water] = waterAvailable ? water.requestedKW(context) : 0
        let climateAvailable = !offline.contains(.chiller) && workshop.performance(of: .chiller) > 0
        requests[.climate] = climateAvailable ? climate.demandSchedule(context).values.reduce(0, +) : 0
        requests[.amenities, default: 0] += environment.pumpKW()
        return requests
    }

    func evaluate(_ voyage: WakeVoyage) -> PlantDayBalance {
        let context = PlantConditions(voyage)
        let shift = workshop.planShift(context)
        let requests = circuitRequests(context, offline: shift.offline)
        let drive = shift.offline.contains(.drive) ? 0 : workshop.performance(of: .drive)
        let electricity = grid.dispatch(load: requests, conditions: context, workshop: workshop, offline: shift.offline,
                                        fuelLitres: fuel.dispatchFuel(context, drive: drive))
        let fuelBalance = fuel.settle(context, drive: drive, generatorUse: electricity.fuelLitres)
        let waterEfficiency = shift.offline.contains(.freshMaker) ? 0 : workshop.performance(of: .freshMaker)
        let waterBalance = water.balance(context, electricFraction: electricity.fraction(.water), performance: waterEfficiency)
        let climateEfficiency = shift.offline.contains(.chiller) ? 0 : workshop.performance(of: .chiller)
        let comfort = climate.distribute(context, servedKW: electricity.served[.climate] ?? 0, efficiency: climateEfficiency)
        let effluent = environment.assess(context, water: waterBalance, powerFraction: electricity.fraction(.amenities))
        return PlantDayBalance(context: context, grid: electricity, water: waterBalance, comfort: comfort, fuel: fuelBalance,
                               environment: effluent, shift: shift, costs: [
                                .shore: grid.stationCost(context, shoreKW: electricity.shoreKW),
                                .bunker: fuelBalance.charge,
                                .water: waterBalance.landingCost(context),
                                .supplies: workshop.purchaseCost(at: context),
                                .labour: shift.overtimeCharge(context: context),
                                .reception: effluent.handlingCharge(),
                                .cleaning: fuel.cleanAtPort && context.alongside ? 12 : 0
                               ], waterPolicy: water.policy)
    }

    func outcome(for voyage: WakeVoyage) -> StationOutcome {
        evaluate(voyage).quote()
    }

    mutating func close(_ voyage: WakeVoyage) {
        guard !voyage.isComplete, voyage.day == enteredDay + log.count else { return }
        apply(evaluate(voyage))
    }

    mutating func apply(_ report: PlantDayBalance) {
        grid.batteryKWh = report.grid.batteryEnd
        water.record(report.water, conditions: report.context)
        climate.temperatures = report.comfort.temperatures
        fuel.record(report.fuel, context: report.context)
        environment.record(report.environment)
        workshop.recordWear(report.equipmentLoads(), context: report.context, offline: report.shift.offline)
        workshop.finishShift(report.shift)
        workshop.receiveParts(at: report.context)
        log.append(PlantWatchRecord(report))
    }

    mutating func alignGeneration(_ voyage: WakeVoyage, reserveUnit: PlantMachine? = nil) {
        let day = PlantConditions(voyage)
        let shift = workshop.planShift(day)
        let demand = circuitRequests(day, offline: shift.offline).values.reduce(0, +)
        var offline = shift.offline
        if let reserveUnit { offline.insert(reserveUnit) }
        grid.balanceSets(target: max(0, demand - grid.availableShore(day)), workshop: workshop, offline: offline)
    }

    mutating func planBunker(_ voyage: WakeVoyage) {
        let day = PlantConditions(voyage)
        guard let callDay = day.alongside ? day.day : PlantConditions.nextPier(after: day.day, voyage: voyage) else { return }
        let next = PlantConditions.nextPier(after: callDay, voyage: voyage) ?? day.finalDay
        let balance = evaluate(voyage)
        let normalBurn = max(balance.fuel.burned, Int(balance.fuel.intensity * Double(day.miles)) + balance.grid.fuelLitres)
        fuel.bunkerOrder = fuel.advisableBunker(until: next, day: day.day, dailyBurn: normalBurn)
    }

    mutating func planFreshWater(_ voyage: WakeVoyage) {
        let context = PlantConditions(voyage)
        let effectiveness = workshop.performance(of: .freshMaker) * (1 - Double(water.membraneScale) / 180)
        water.production = water.setpointForBalance(context, effectiveness: effectiveness)
    }
}

enum PlantExpense: String, CaseIterable, Identifiable {
    case shore = "Shore electricity", bunker = "Bunker lift", water = "Water landing"
    case supplies = "Spare parts", labour = "Overtime", reception = "Reception", cleaning = "Hull service"
    var id: Self { self }
}

struct PlantDayBalance {
    let context: PlantConditions
    let grid: PlantGridReport
    let water: PlantWaterReport
    let comfort: PlantComfortReport
    let fuel: PlantBunkerReport
    let environment: PlantEnvironmentalReport
    let shift: PlantShift
    let costs: [PlantExpense: Int]
    let waterPolicy: PlantWaterPolicy

    func equipmentLoads() -> [PlantMachine: Double] {
        var result = Dictionary(uniqueKeysWithValues: PlantGrid.sets.map { ($0, Double(grid.loadingPercent($0)) / 100) })
        result[.freshMaker] = Double(water.made) / 240
        result[.chiller] = Double(comfort.served.values.reduce(0, +)) / 226
        result[.drive] = min(1.25, Double(fuel.miles) / Double(max(1, context.underwayHours)) / 18)
        return result
    }

    func charge() -> Int { min(180, costs.values.reduce(0, +)) }

    func guestImpact() -> Int {
        let effects = grid.hotelEffect() + water.serviceEffect(policy: waterPolicy) + fuel.scheduleEffect() + comfort.comfortEffect()
        let stabilityBonus = grid.constrainedCircuits().isEmpty && !water.belowReserve && fuel.passageDelay() == 0 ? 1 : 0
        return min(2, max(-4, effects + stabilityBonus))
    }

    func quote() -> StationOutcome {
        let cut = grid.constrainedCircuits().count
        let summary = "\(fuel.miles)/\(fuel.plannedMiles) nm; \(water.closingFresh) m³ fresh; \(cut) constrained circuits; \(shift.worked) workshop h."
        return StationOutcome(cost: charge(), mood: guestImpact(), summary: summary)
    }

    func gridUtilisation() -> Int {
        let requested = grid.demand.values.reduce(0, +)
        return requested > 0 ? grid.served.values.reduce(0, +) * 100 / requested : 100
    }
}

struct PlantWatchRecord: Codable, Equatable, Identifiable {
    let day: Int, cost: Int, mood: Int, fuel: Int, fresh: Int, miles: Int, battery: Int, servedPercent: Int
    let workshopHours: Int, burnt: Int, cabinTenths: Int, contained: Int
    var id: Int { day }

    init(_ balance: PlantDayBalance) {
        day = balance.context.day; cost = balance.charge(); mood = balance.guestImpact()
        fuel = balance.fuel.closingFuel; fresh = balance.water.closingFresh; miles = balance.fuel.miles
        battery = balance.grid.batteryEnd; servedPercent = balance.gridUtilisation()
        workshopHours = balance.shift.worked; burnt = balance.fuel.burned
        cabinTenths = balance.comfort.temperatures[.cabins] ?? 220; contained = balance.environment.closing
    }

    func checkBounds() throws {
        guard (1...14).contains(day), (0...180).contains(cost), (-4...2).contains(mood), (0...96_000).contains(fuel),
              (0...620).contains(fresh), (0...400).contains(miles), (0...3_600).contains(battery),
              (0...100).contains(servedPercent), (0...27).contains(workshopHours), (0...96_000).contains(burnt),
              (40...420).contains(cabinTenths), (0...460).contains(contained) else { throw WakeArchiveFault.invalid }
    }
}
