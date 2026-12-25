import Foundation

enum PlantStrategy: String, Identifiable, CaseIterable {
    case posted = "Current orders", thrift = "Stretch stores", comfort = "Protect comfort", renewal = "Service window"
    var id: Self { self }

    func stage(on current: PlantStation, voyage: WakeVoyage) -> PlantStation {
        var next = current
        let conditions = PlantConditions(voyage)
        switch self {
        case .posted: return current
        case .thrift:
            next.fuel.speed = min(15, next.fuel.scheduleSpeed(conditions))
            next.fuel.priority = .shared
            next.water.policy = .prudent
            next.water.reuseLaundry = true
            next.climate.thermalSetback(conditions)
            next.grid.priority = .water
            next.grid.batteryMode = .buffer
            next.planFreshWater(voyage)
            next.alignGeneration(voyage)
        case .comfort:
            next.fuel.speed = next.fuel.scheduleSpeed(conditions)
            next.fuel.priority = .hotel
            next.climate.setAll(22)
            next.climate.ventilation = .normal
            next.climate.priority = .cabins
            next.grid.priority = .comfort
            next.water.policy = .standard
            next.water.production = 200
            next.grid.batteryMode = .buffer
            next.alignGeneration(voyage)
        case .renewal:
            if let unit = current.workshop.weakMachines().first ?? PlantMachine.allCases.min(by: {
                current.workshop.condition($0) < current.workshop.condition($1)
            }) {
                _ = next.workshop.schedule(unit, scope: current.workshop.suggestedJob(for: unit),
                                           due: voyage.day, priority: 3, voyage: voyage)
            }
            next.workshop.overtime = true
            next.workshop.provisionQueue()
            next.grid.shoreEnabled = true
            next.grid.batteryMode = conditions.alongside ? .recharge : .buffer
            next.alignGeneration(voyage)
        }
        return next
    }
}

enum PlantContingency: String, Identifiable, CaseIterable {
    case routine = "Posted conditions", shore = "Shore outlet unavailable", supply = "Delivery missed", relay = "Port set unavailable"
    var id: Self { self }

    func introduce(into state: inout PlantStation) {
        switch self {
        case .routine: break
        case .shore: state.grid.shoreEnabled = false
        case .supply: state.fuel.bunkerOrder = 0; state.water.landingOrder = 0; state.workshop.requisition.removeAll()
        case .relay: state.workshop.health[.portSet] = 15
        }
    }
}

struct PlantPassageProjection {
    var rows: [PlantWatchRecord] = []

    static func run(_ station: PlantStation, voyage: WakeVoyage, strategy: PlantStrategy, contingency: PlantContingency) -> Self {
        guard !voyage.isComplete else { return Self() }
        var copy = strategy.stage(on: station, voyage: voyage)
        contingency.introduce(into: &copy)
        var clock = voyage
        var rows: [PlantWatchRecord] = []
        for day in voyage.day...voyage.days {
            if day > clock.day { clock.openNextWatch() }
            let balance = copy.evaluate(clock)
            copy.apply(balance)
            if let final = copy.log.last { rows.append(final) }
        }
        return Self(rows: rows)
    }

    func projectedOutlay() -> Int { rows.reduce(0) { $0 + $1.cost } }

    func firstShortfall() -> Int? { rows.first(where: { $0.servedPercent < 95 })?.day }

    func minimumFresh() -> Int? { rows.map(\.fresh).min() }

    func maintenanceHours() -> Int { rows.reduce(0) { $0 + $1.workshopHours } }

    func fuelPerMile() -> Double? {
        let distance = rows.reduce(0) { $0 + $1.miles }
        return distance > 0 ? Double(rows.reduce(0) { $0 + $1.burnt }) / Double(distance) : nil
    }

    func lowFuelDay(floor: Int) -> Int? { rows.first { $0.fuel <= floor }?.day }

    func affectedWatches() -> Int { rows.filter { $0.mood < 0 }.count }
}

enum PlantArea: String, Identifiable, CaseIterable {
    case switchboard = "Switchboard", bunker = "Fuel & passage", water = "Water works", climate = "Climate control"
    case bay = "Maintenance bay", environment = "Environmental desk", planning = "Passage planner", journal = "Meter log"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .switchboard: "bolt.horizontal.circle"
        case .bunker: "fuelpump"
        case .water: "drop"
        case .climate: "thermometer.medium"
        case .bay: "wrench.and.screwdriver"
        case .environment: "leaf"
        case .planning: "point.topleft.down.curvedto.point.bottomright.up"
        case .journal: "list.bullet.rectangle"
        }
    }
}

struct PlantAdvisory: Identifiable {
    let area: PlantArea
    let level: Int
    let title: String
    let detail: String
    var id: PlantArea { area }

    static func evaluate(station: PlantStation, balance b: PlantDayBalance) -> [Self] {
        var findings: [Self] = []
        if let item = electricReview(b) { findings.append(item) }
        if let item = waterReview(station, b) { findings.append(item) }
        if let item = passageReview(station, b) { findings.append(item) }
        if let item = climateReview(b) { findings.append(item) }
        if let item = maintenanceReview(station, b) { findings.append(item) }
        if let item = receptionReview(b) { findings.append(item) }
        return findings.sorted { $0.level == $1.level ? $0.area.rawValue < $1.area.rawValue : $0.level > $1.level }
    }

    private static func electricReview(_ b: PlantDayBalance) -> Self? {
        let lost = b.grid.constrainedCircuits()
        guard !lost.isEmpty else { return nil }
        return Self(area: .switchboard, level: b.grid.shortfall(.essential) > 0 ? 3 : 2,
                    title: "Short supply on " + String(lost.count) + " circuits",
                    detail: "Review set loading or switch the delivery priority. First affected load: " + lost[0].rawValue + ".")
    }

    private static func waterReview(_ station: PlantStation, _ b: PlantDayBalance) -> Self? {
        if b.water.unmetGuest > 0 {
            return Self(area: .water, level: 3, title: "Guest water demand exceeds supply",
                        detail: "Add production or arrange a landing. The guest shortfall is \(b.water.unmetGuest) m³.")
        }
        guard b.water.belowReserve || b.water.discarded > 0 else { return nil }
        return Self(area: .water, level: 1, title: b.water.belowReserve ? "Below freshwater target" : "Production exceeds storage",
                    detail: "Target \(station.water.reserveFloor()) m³. Projected closing tank \(b.water.closingFresh) m³.")
    }

    private static func passageReview(_ station: PlantStation, _ b: PlantDayBalance) -> Self? {
        guard b.fuel.passageDelay() > 0 || b.fuel.closingFuel <= station.fuel.protectedFuel() + 2_000 else { return nil }
        return Self(area: .bunker, level: b.fuel.passageDelay() > 30 ? 3 : 1, title: "Check passage margin",
                    detail: "Projected passage \(b.fuel.miles) of \(b.fuel.plannedMiles) nm, with \(b.fuel.closingFuel) L in the bunker.")
    }

    private static func climateReview(_ b: PlantDayBalance) -> Self? {
        guard let zone = b.comfort.rankedZones().first, b.comfort.excess(zone) > 1 else { return nil }
        return Self(area: .climate, level: b.comfort.excess(zone) > 4 ? 3 : 2,
                    title: zone.rawValue + " outside comfort band", detail: "Adjust zone priority or inspect electrical supply to the climate plant.")
    }

    private static func maintenanceReview(_ station: PlantStation, _ b: PlantDayBalance) -> Self? {
        if let held = station.workshop.rankedOrders().first(where: { $0.due <= b.context.day && b.shift.held[$0.machine] != nil }) {
            return Self(area: .bay, level: 2, title: "Work order held", detail: held.machine.rawValue + " · " + b.shift.status(held))
        }
        guard let weakest = station.workshop.weakMachines().first, station.workshop.queueOrder(machine: weakest) == nil else { return nil }
        return Self(area: .bay, level: station.workshop.condition(weakest) < 38 ? 3 : 1,
                    title: "Condition survey due", detail: weakest.rawValue + " is at " + String(station.workshop.condition(weakest)) + "%. Review a service slot.")
    }

    private static func receptionReview(_ b: PlantDayBalance) -> Self? {
        guard b.environment.fillPercent() > 75 || b.environment.extraCrates > 0 else { return nil }
        return Self(area: .environment, level: b.environment.overflow > 0 ? 3 : 2, title: b.environment.disposition(),
                    detail: "The closing holding tank is \(b.environment.fillPercent())% full. Check treatment and the next berth.")
    }
}
