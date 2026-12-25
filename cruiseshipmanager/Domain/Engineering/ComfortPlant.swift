import Foundation

enum PlantZone: String, Codable, Identifiable, CaseIterable {
    case cabins = "Guest cabins", lounge = "Public rooms", mess = "Crew spaces"
    var id: Self { self }

    func occupiedLoad(_ conditions: PlantConditions) -> Double {
        switch self {
        case .cabins: Double(conditions.guests) * (conditions.portCall ? 0.003 : 0.004)
        case .lounge: Double(conditions.guests) * (conditions.portCall ? 0.002 : 0.006)
        case .mess: 1.4 + Double(conditions.serviceCrew) / 25
        }
    }

    var capacityKW: Int { switch self { case .cabins: 100; case .lounge: 82; case .mess: 44 } }
}

enum PlantVentilation: String, CaseIterable, Identifiable, Codable {
    case gentle = "Low circulation", normal = "Normal", boost = "High circulation"
    var id: Self { self }
    var factor: Double { switch self { case .gentle: 0.70; case .normal: 1; case .boost: 1.24 } }
}

struct PlantClimate: Codable, Equatable {
    var setpoints: [PlantZone: Int] = [.cabins: 22, .lounge: 22, .mess: 22]
    var temperatures: [PlantZone: Int] = [.cabins: 224, .lounge: 230, .mess: 220]
    var ventilation = PlantVentilation.normal
    var priority = PlantZone.cabins
    var recoverHeat = true

    func validate() throws {
        guard Set(setpoints.keys) == Set(PlantZone.allCases), Set(temperatures.keys) == Set(PlantZone.allCases),
              setpoints.values.allSatisfy({ (18...26).contains($0) }),
              temperatures.values.allSatisfy({ (40...420).contains($0) }) else { throw WakeArchiveFault.invalid }
    }

    func drift(_ zone: PlantZone, conditions: PlantConditions) -> Double {
        let start = Double(temperatures[zone] ?? 220) / 10
        let external = 0.66 * conditions.air + 0.34 * conditions.sea
        return start * 0.46 + external * 0.54 + zone.occupiedLoad(conditions)
    }

    func zoneDemand(_ zone: PlantZone, context: PlantConditions) -> Int {
        let ambient = drift(zone, conditions: context)
        let target = Double(setpoints[zone] ?? 22)
        let delta = max(0, abs(ambient - target) - 0.35)
        let heatingCredit = recoverHeat && ambient < target ? 0.80 : 1
        return min(zone.capacityKW, Int(ceil((Double(zone.capacityKW) * delta / 8 + 5) * ventilation.factor * heatingCredit)))
    }

    func demandSchedule(_ context: PlantConditions) -> [PlantZone: Int] {
        Dictionary(uniqueKeysWithValues: PlantZone.allCases.map { ($0, zoneDemand($0, context: context)) })
    }

    func temper(_ zone: PlantZone, context: PlantConditions, delivered: Int, demand: Int, performance: Double) -> Int {
        let start = drift(zone, conditions: context)
        let target = Double(setpoints[zone] ?? 22)
        let fraction = demand == 0 ? 1 : min(1, Double(delivered) / Double(demand))
        let achievable = min(9, abs(start - target)) * fraction * performance
        let end = start + (target >= start ? 1 : -1) * achievable
        return min(420, max(40, Int((end * 10).rounded())))
    }

    func distribute(_ context: PlantConditions, servedKW: Int, efficiency: Double) -> PlantComfortReport {
        let requests = demandSchedule(context)
        let zones = [priority] + PlantZone.allCases.filter { $0 != priority }
        var remaining = servedKW, results: [PlantZone: Int] = [:], allocation: [PlantZone: Int] = [:]
        for zone in zones {
            let needed = requests[zone] ?? 0
            let assigned = min(remaining, needed)
            results[zone] = temper(zone, context: context, delivered: assigned, demand: needed, performance: efficiency)
            allocation[zone] = assigned
            remaining -= assigned
        }
        return PlantComfortReport(temperatures: results, served: allocation, demand: requests)
    }

    mutating func setAll(_ degrees: Int) {
        let target = min(26, max(18, degrees))
        for zone in PlantZone.allCases { setpoints[zone] = target }
    }

    mutating func thermalSetback(_ context: PlantConditions) {
        for zone in PlantZone.allCases {
            let drift = self.drift(zone, conditions: context)
            setpoints[zone] = zone == .cabins ? (drift > 22 ? 23 : 21) : (drift > 22 ? 25 : 20)
        }
        ventilation = .gentle
    }
}

struct PlantComfortReport {
    let temperatures: [PlantZone: Int]
    let served: [PlantZone: Int]
    let demand: [PlantZone: Int]

    func degrees(_ zone: PlantZone) -> Double { Double(temperatures[zone] ?? 220) / 10 }

    func excess(_ zone: PlantZone) -> Double {
        let temperature = degrees(zone)
        return max(0, temperature - 25.5, 19.5 - temperature)
    }

    func rankedZones() -> [PlantZone] {
        PlantZone.allCases.sorted {
            let a = excess($0), b = excess($1)
            return a == b ? $0.rawValue < $1.rawValue : a > b
        }
    }

    func comfortEffect() -> Int {
        let most = rankedZones().first.map(excess) ?? 0
        if most > 4 || excess(.cabins) > 2.5 { return -2 }
        if most > 1 { return -1 }
        return most == 0 ? 1 : 0
    }

    func ventilationServed() -> Int {
        let requested = demand.values.reduce(0, +)
        return requested > 0 ? served.values.reduce(0, +) * 100 / requested : 100
    }
}

enum PlantWasteMode: String, CaseIterable, Identifiable, Codable {
    case economical = "Minimum run", regular = "Scheduled run", extended = "Extended run"
    var id: Self { self }
}

struct PlantEnvironmental: Codable, Equatable {
    var holding = 60
    var separated = 8
    var mode = PlantWasteMode.regular
    var bookReception = true
    var sortingCrew = 1

    func validate() throws {
        guard (0...460).contains(holding), (0...85).contains(separated), (0...3).contains(sortingCrew) else {
            throw WakeArchiveFault.invalid
        }
    }

    func processTarget() -> Int {
        switch mode { case .economical: 70; case .regular: 125; case .extended: 170 }
    }

    func pumpKW() -> Int { 4 + processTarget() / 8 }

    func assess(_ context: PlantConditions, water: PlantWaterReport, powerFraction: Double) -> PlantEnvironmentalReport {
        let incoming = water.consumed * 65 / 100
        let returned = context.alongside && bookReception ? min(holding, 220) : 0
        let treatment = min(holding - returned + incoming, Int(Double(processTarget()) * powerFraction))
        let untreated = holding - returned + incoming - treatment
        let emergency = max(0, untreated - 460)
        let generated = 4 + context.guests / 180
        let actualCrew = min(sortingCrew, context.serviceCrew / 8)
        let recovered = min(generated, actualCrew * 3)
        let offloaded = context.alongside && bookReception ? separated : 0
        let spillover = max(0, separated - offloaded + recovered - 85)
        return PlantEnvironmentalReport(incoming: incoming, processed: treatment, offloaded: returned,
                                        closing: min(460, untreated), crates: min(85, separated - offloaded + recovered),
                                        sentCrates: offloaded, overflow: emergency, extraCrates: spillover, unsorted: generated - recovered, sortCrew: actualCrew)
    }

    func forecastHolding(_ days: Int, inflow: Int) -> Int {
        min(460, max(0, holding + max(0, days) * (inflow - processTarget())))
    }

    mutating func record(_ report: PlantEnvironmentalReport) {
        holding = report.closing
        separated = report.crates
    }
}

struct PlantEnvironmentalReport {
    let incoming: Int, processed: Int, offloaded: Int, closing: Int
    let crates: Int, sentCrates: Int, overflow: Int, extraCrates: Int, unsorted: Int, sortCrew: Int

    func handlingCharge() -> Int {
        min(32, (offloaded + 19) / 20 + (sentCrates + 4) / 5 + (overflow + 4) / 5 + extraCrates + unsorted * 2 + sortCrew)
    }

    func fillPercent() -> Int { closing * 100 / 460 }

    func disposition() -> String {
        if overflow > 0 || extraCrates > 0 { return "Contingency holding in use" }
        if closing > 350 { return "Plan a reception booking" }
        if offloaded > 0 || sentCrates > 0 { return "Port reception booked" }
        return "Contained on board"
    }
}
