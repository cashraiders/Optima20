import Foundation

/// All quantities are game units, rounded at the source. Material never disappears at a missed pier.
enum EcoStream: String, Codable, CaseIterable, Identifiable {
    case organics = "Organics", packaging = "Containers", fibre = "Cardboard", glass = "Glass", residual = "Mixed waste"
    var id: Self { self }

    func handlingTime(_ kilos: Int) -> Int {
        let trays = (kilos + 4) / 5
        switch self {
        case .organics: return trays * 2
        case .packaging: return trays * 4
        case .fibre: return trays
        case .glass: return trays * 3
        case .residual: return 0
        }
    }

    func volume(_ kilos: Int, baled: Bool) -> Int {
        switch self {
        case .organics: return kilos * 2
        case .packaging: return kilos * (baled ? 3 : 9)
        case .fibre: return kilos * (baled ? 2 : 6)
        case .glass: return kilos
        case .residual: return kilos * 4
        }
    }

    func baseline(_ facts: EcoInputs) -> Int {
        let passengers = facts.passengers
        switch self {
        case .organics: return passengers / 13 + facts.mealScraps
        case .packaging: return passengers / 17 + max(0, facts.air.warmth - 22) * 2
        case .fibre: return passengers / 30 + facts.packages * 2
        case .glass: return passengers / 44 + (facts.port.alongside ? 0 : 7)
        case .residual: return passengers / 24 + facts.crew
        }
    }

    func recovery(_ port: EcoLanding) -> Int {
        if self == .residual { return 0 }
        if port.vendor == .circular { return self == .glass ? 100 : 95 }
        switch self {
        case .organics: return port.zone.isMultiple(of: 3) ? 58 : 78
        case .fibre: return port.rain > 60 ? 64 : 90
        case .packaging: return port.zone.isMultiple(of: 2) ? 72 : 83
        case .glass: return 96
        case .residual: return 0
        }
    }

    func avoidedEmissions(_ kilos: Int) -> Int {
        let factor: Int
        switch self {
        case .organics: factor = 13
        case .glass: factor = 4
        case .packaging: factor = 22
        case .fibre: factor = 7
        case .residual: factor = 0
        }
        return kilos * factor / 10
    }

    func improvement(_ flow: EcoFlow) -> String {
        if flow.rejects > flow.produced / 5 && self != .residual { return "Move up the sorting line or add a sorting shift." }
        if flow.end > flow.loaded { return "Give this stream priority on the next truck." }
        if flow.loaded > flow.recycled + 8 && self != .residual { return "Compare the circular contractor for a higher recovery rate." }
        switch self {
        case .organics: return "Compare galley surplus plans to reduce scraps."
        case .packaging: return "Issue more refill bottles and recover them next watch."
        case .fibre: return "Swap single-use boxes for return crates."
        case .glass: return "Replace bottled drinks with fountain service."
        case .residual: return "Recover more at the sorting line to reduce mixed waste."
        }
    }
}

struct EcoInputs {
    let port: PortAlmanac
    let air: HarborAir
    let approach: PortApproach
    let passengers: Int, crew: Int, handlers: Int, mealScraps: Int, packages: Int
    let engine: PlantDayBalance?
    let finalDay: Bool

    init(_ voyage: WakeVoyage) {
        port = PortAlmanac(voyage, delay: voyage.shore?.delay ?? 0)
        air = port.weather
        finalDay = voyage.day == voyage.days
        approach = voyage.shore?.approach ?? PortApproach()
        let food = voyage.galley?.preview(voyage).receipt
        mealScraps = food.map { min(280, $0.plateWaste + $0.stockWaste / 4) } ?? 38
        packages = food.map { ($0.landed + 5) / 6 } ?? (port.alongside ? 17 : 3)
        passengers = PlantConditions(voyage).guests
        crew = voyage.allocatedCrew
        handlers = voyage.allocation(for: .crew).crew
        engine = voyage.plant?.evaluate(voyage)
    }

    func shoreWindow() -> Int {
        guard port.alongside, approach.berth != .launch else { return 0 }
        return max(0, port.lastBoarding(approach) - port.openTime(approach) - approach.returnBuffer)
    }

    func refillDemand() -> Int {
        let thirsty = min(95, 55 + max(0, air.warmth - 18) * 2)
        return passengers * thirsty / 100
    }

    func utilityHeadroom() -> Int {
        guard let engine else { return 100 }
        return Int(engine.grid.fraction(.amenities) * 100)
    }

    func spillRisk(for stream: EcoStream) -> Int {
        switch stream {
        case .organics: return max(0, air.warmth - 22) + 2
        case .fibre: return port.alongside ? air.rain / 5 : 3
        case .packaging: return 8 + max(0, 5 - handlers)
        case .glass: return max(1, air.swell / 3)
        case .residual: return 0
        }
    }
}

struct EcoReuse: Codable, Equatable {
    var issue = 400
    var collect = true
    var crates = true
    var fountain = false
    var replace = 0

    func verify() throws {
        guard (0...1600).contains(issue), issue.isMultiple(of: 100),
              (0...300).contains(replace), replace.isMultiple(of: 50) else { throw WakeArchiveFault.invalid }
    }

    func recovered(_ borrowed: Int, port: Bool) -> Int {
        let returnRate = collect ? (port ? 96 : 99) : (port ? 81 : 89)
        return min(borrowed, (borrowed * returnRate + 50) / 100)
    }

    func washLimit(_ facts: EcoInputs) -> Int {
        let dry = facts.engine?.water.belowReserve == true
        return (dry ? 320 : 1650) * facts.utilityHeadroom() / 100
    }

    func issueTarget(_ facts: EcoInputs, available: Int) -> Int {
        let target = min(facts.refillDemand(), available)
        return min(1600, ((target + 99) / 100) * 100)
    }

    func supplyOrder(_ shelf: EcoBottleRun, days: Int) -> Int {
        let shrinkage = max(0, shelf.lost * max(0, days - 1))
        let missing = max(0, issue + shrinkage - shelf.total)
        return min(300, (missing + 49) / 50 * 50)
    }

    func avoided(_ stream: EcoStream, facts: EcoInputs, run: EcoBottleRun) -> Int {
        switch stream {
        case .packaging: return run.issued / 16
        case .glass: return fountain ? facts.passengers / 60 : 0
        case .fibre: return crates ? facts.packages * 2 : 0
        case .residual: return crates ? facts.packages / 4 : 0
        case .organics: return 0
        }
    }
}

struct EcoBottleRun: Codable, Equatable {
    let washed: Int, received: Int, lost: Int, issued: Int, dirty: Int, clean: Int
    var total: Int { clean + dirty + issued }

    static func circulate(_ plan: EcoReuse, facts: EcoInputs, previous: EcoBottleRun?) -> Self {
        let checkedOut = previous?.issued ?? 0
        let returned = plan.recovered(checkedOut, port: facts.port.alongside)
        let used = returned + (previous?.dirty ?? 0)
        let clean = previous?.clean ?? 850
        let washed = min(used, plan.washLimit(facts))
        let incoming = facts.shoreWindow() >= 20 ? min(plan.replace, max(0, 1800 - used - clean)) : 0
        let available = clean + washed + incoming
        let issued = min(available, plan.issue, facts.refillDemand())
        return Self(washed: washed, received: incoming, lost: checkedOut - returned, issued: issued, dirty: used - washed, clean: available - issued)
    }

    func verify(previous: Self?) throws {
        let fields = [washed, received, lost, issued, dirty, clean]
        guard fields.allSatisfy({ (0...1800).contains($0) }), total <= 1800,
              received <= 300, issued <= 1600, lost <= previous?.issued ?? 0,
              dirty + washed + lost == (previous?.dirty ?? 0) + (previous?.issued ?? 0),
              clean + issued == (previous?.clean ?? 850) + received + washed else { throw WakeArchiveFault.invalid }
    }

    func expense(_ plan: EcoReuse) -> Int {
        let service = (washed + 119) / 120 + (received + 14) / 15
        return service + (plan.collect ? 5 : 0) + (plan.crates ? 3 : 0) + (plan.fountain ? 6 : 0)
    }

    func shortfall(_ facts: EcoInputs, plan: EcoReuse) -> String {
        let target = min(plan.issue, facts.refillDemand())
        if issued < target {
            return dirty > 0 ? "\(target - issued) unfilled. The wash line is constrained by utilities." : "\(target - issued) unfilled. Order bottles for a pier call."
        }
        if issued < facts.refillDemand() { return "\(facts.refillDemand() - issued) more guests would accept a refill bottle." }
        return "Every refill request can be filled."
    }
}

struct EcoFlow: Codable, Equatable, Identifiable {
    let stream: EcoStream
    let start: Int, source: Int, avoided: Int
    var rejects = 0
    var blended = 0
    var remade = 0
    var loaded = 0
    var recycled = 0
    var id: EcoStream { stream }
    var produced: Int { source - avoided }
    var end: Int { start + produced - rejects + blended - remade - loaded }

    func validate(starting: Int) throws {
        guard start == starting, (0...2000).contains(source), (0...source).contains(avoided),
              (0...produced).contains(rejects), (0...10000).contains(blended), (0...2000).contains(remade),
              (0...3000).contains(loaded), (0...loaded).contains(recycled), end >= 0,
              stream == .residual ? rejects + remade + recycled == 0 : blended == 0 else { throw WakeArchiveFault.invalid }
    }

    func retainedPercent() -> Int {
        let input = start + produced + blended
        return input == 0 ? 0 : end * 100 / input
    }

    func diversionPercent() -> Int {
        let disposed = remade + loaded
        return disposed == 0 ? 0 : 100 * (remade + recycled) / disposed
    }
}
