import Foundation

enum EcoStandard: String, Codable, CaseIterable {
    case introductory = "Harbor", advanced = "Ocean", flagship = "Flagship"

    var goal: (divert: Int, prevent: Int, carbon: Int) {
        switch self {
        case .introductory: (40, 6, 105)
        case .advanced: (55, 10, 87)
        case .flagship: (68, 15, 75)
        }
    }

    func cap(passengers: Int) -> Int {
        (passengers * goal.carbon + 99) / 100
    }

    func qualifies(_ record: EcoRecord) -> Bool {
        record.carbon.net <= cap(passengers: record.guests) &&
        record.producedPercent() <= 100 - goal.prevent &&
        record.volume() <= EcoRecord.storage
    }
}

struct EcoCarbon: Codable, Equatable {
    let source: Int, treatment: Int, handling: Int, plant: Int, saved: Int
    var net: Int { max(0, source + treatment + handling + plant - saved) }

    init(_ bins: [EcoFlow], landing: EcoLanding, bottles: EcoBottleRun, facts: EcoInputs, project: EcoBuild, work: EcoWork) {
        source = bins.reduce(0) { $0 + $1.produced * 2 }
        treatment = bins.reduce(0) { $0 + ($1.loaded - $1.recycled) * 3 / 2 }
        handling = (landing.loaded + 599) / 600 * 21 + bottles.received / 2 + bottles.washed / 50 + (work.baled ? 14 : 0)
        // The game charges this department a small share of modeled engine consumption.
        plant = facts.engine.map { $0.fuel.burned / 90 } ?? (facts.port.alongside ? 130 : 195)
        saved = bins.reduce(0) { $0 + $1.stream.avoidedEmissions($1.recycled) } + project.credit(batches: work.batches)
    }

    func check(_ record: EcoRecord) throws {
        let bins = record.flows
        guard source == bins.reduce(0, { $0 + $1.produced * 2 }),
              treatment == bins.reduce(0, { $0 + ($1.loaded - $1.recycled) * 3 / 2 }),
              handling == (record.loaded() + 599) / 600 * 21 + record.bottles.received / 2 + record.bottles.washed / 50 + (record.baled ? 14 : 0),
              saved == bins.reduce(0, { $0 + $1.stream.avoidedEmissions($1.recycled) }) + record.project.credit(batches: record.batches),
              (0...1100).contains(plant) else { throw WakeArchiveFault.invalid }
    }

    func largestSource() -> String {
        let rows = [("Materials", source), ("Disposal", treatment), ("Handling", handling), ("Energy", plant)]
        return rows.max { $0.1 < $1.1 }?.0 ?? "Materials"
    }
}

struct EcoRecord: Codable, Equatable, Identifiable {
    static let storage = 5200
    let day: Int, guests: Int
    let bottles: EcoBottleRun
    let flows: [EcoFlow]
    let baled: Bool, project: EcoBuild, batches: Int
    let carbon: EcoCarbon
    let charge: Int
    var id: Int { day }

    func verify(after previous: EcoRecord?) throws {
        guard (1...5000).contains(guests), (0...5).contains(batches),
              flows.map(\.stream) == EcoStream.allCases, (0...180).contains(charge)
        else { throw WakeArchiveFault.invalid }
        try bottles.verify(previous: previous?.bottles)
        for (i, flow) in flows.enumerated() {
            try flow.validate(starting: previous?.flows[i].end ?? 0)
            guard flow.remade == batches * (project.recipe[flow.stream] ?? 0) else { throw WakeArchiveFault.invalid }
        }
        guard flows.reduce(0, { $0 + $1.blended }) == flows.reduce(0, { $0 + $1.rejects }), loaded() <= 2400
        else { throw WakeArchiveFault.invalid }
        try carbon.check(self)
    }

    func volume() -> Int {
        flows.reduce(0) { $0 + $1.stream.volume($1.end, baled: baled) }
    }

    func loaded() -> Int {
        flows.reduce(0) { $0 + $1.loaded }
    }

    func recovered() -> Int {
        flows.reduce(0) { $0 + $1.recycled + $1.remade }
    }

    func producedPercent() -> Int {
        let input = flows.reduce(0) { $0 + $1.source }
        return flows.reduce(0) { $0 + $1.produced } * 100 / max(1, input)
    }

    func transferLoss() -> Int {
        flows.reduce(0) { $0 + $1.loaded - $1.recycled }
    }

    func passengerEffect() -> Int {
        let breach = max(0, volume() - Self.storage)
        let bonus = (producedPercent() <= 90 ? 1 : 0) + (batches > 0 ? 1 : 0)
        return breach > 0 ? -min(4, 1 + breach / 1200) : bonus
    }

    func quote() -> StationOutcome {
        let note = volume() > Self.storage ? " Overflow bay in use." : ""
        return StationOutcome(cost: charge, mood: passengerEffect(),
                              summary: "\(loaded()) kg landed, \(recovered()) kg recovered, \(carbon.net) carbon points.\(note)")
    }

    func manifest() -> String {
        let rows = flows.map { "\($0.stream.rawValue) · \($0.loaded) kg landed · \($0.recycled) kg recovered · \($0.end) kg held" }
        return (["Day \(day) · \(carbon.net) carbon points · $\(charge) quoted"] + rows).joined(separator: "\n")
    }
}

struct EcoOrder: Codable, Equatable {
    var reuse = EcoReuse()
    var line = EcoLine()
    var freight = EcoFreight()
    var standard = EcoStandard.advanced

    func verify(_ voyage: WakeVoyage) throws {
        try reuse.verify()
        try line.validate()
        try freight.verify(voyage)
    }

    func commission(_ facts: EcoInputs, previous: EcoRecord?) -> EcoShift {
        let bottles = EcoBottleRun.circulate(reuse, facts: facts, previous: previous?.bottles)
        var work = EcoWork(self, facts: facts, bottles: bottles, previous: previous)
        work.sort(line, facts: facts)
        let sorted = work
        work.make(line)
        var landing = EcoLanding(freight, facts: facts)
        landing.discharge(&work, plan: freight, finalDay: facts.finalDay)
        let carbon = EcoCarbon(work.bins, landing: landing, bottles: bottles, facts: facts, project: line.project, work: work)
        let total = bottles.expense(reuse) + line.expense(work) + landing.expense()
        let result = EcoRecord(day: facts.port.day, guests: facts.passengers, bottles: bottles, flows: work.bins, baled: work.baled,
                               project: line.project, batches: work.batches, carbon: carbon, charge: min(180, total))
        return EcoShift(record: result, work: work, sorted: sorted, landing: landing)
    }
}

struct EcoShift {
    let record: EcoRecord
    let work: EcoWork, sorted: EcoWork
    let landing: EcoLanding

    func constraints(_ order: EcoOrder) -> [String] {
        var warnings: [String] = []
        if order.line.compress && !work.baled { warnings.append("Low amenities power. The baler is offline.") }
        if work.batches < order.line.target {
            let missing = order.line.project.shortages(sorted.bins, demand: order.line.target)
            warnings.append(missing.isEmpty ? "Insufficient workshop minutes." : "Workshop short by " + missing.joined(separator: ", ") + ".")
        }
        if record.volume() > EcoRecord.storage { warnings.append("Overflow enters the guest corridor. Free space at the next pier.") }
        if order.reuse.replace > 0 && record.bottles.received == 0 { warnings.append("Bottle delivery awaits pier access or free storage.") }
        return warnings
    }

    func busiestStream() -> EcoFlow? {
        work.bins.filter { $0.end > 0 }.max { $0.stream.volume($0.end, baled: work.baled) < $1.stream.volume($1.end, baled: work.baled) }
    }
}

struct EcoStation: StationProgram {
    let entered: Int
    var order: EcoOrder
    private(set) var log: [EcoRecord] = []

    static func initial(_ voyage: WakeVoyage) -> Self {
        var order = EcoOrder()
        order.line.shifts = voyage.allocation(for: .crew).crew >= 4 ? 2 : 3
        order.reuse.fountain = voyage.route != .nordic
        return Self(entered: voyage.day, order: order)
    }

    func validate(for voyage: WakeVoyage) throws {
        guard (3...14).contains(voyage.days), (1...voyage.days).contains(voyage.day),
              (1...voyage.day).contains(entered), log.count == voyage.day - entered + (voyage.isComplete ? 1 : 0)
        else { throw WakeArchiveFault.invalid }
        try order.verify(voyage)
        var prior: EcoRecord?
        for (index, record) in log.enumerated() {
            guard record.day == entered + index else { throw WakeArchiveFault.invalid }
            try record.verify(after: prior)
            prior = record
        }
    }

    func outcome(for voyage: WakeVoyage) -> StationOutcome {
        guard !voyage.isComplete, voyage.day == entered + log.count else {
            return StationOutcome(cost: 0, mood: 0, summary: "Sustainability watch closed.")
        }
        return order.commission(EcoInputs(voyage), previous: log.last).record.quote()
    }

    mutating func close(_ voyage: WakeVoyage) {
        guard !voyage.isComplete, voyage.day == entered + log.count else { return }
        log.append(order.commission(EcoInputs(voyage), previous: log.last).record)
    }

    mutating func prepareWorkshop(_ work: EcoWork) {
        let completed = Set(log.filter { $0.batches > 0 }.map(\.project))
        guard let choice = work.recommendProject(previous: completed) else { return }
        order.line.project = choice
        order.line.target = choice.batches(work.bins, labor: work.minutes - work.sorting, limit: 5)
    }

    func itinerary(_ voyage: WakeVoyage) -> [EcoRecord] {
        var walk = voyage
        walk.eco = self
        while !walk.isComplete && !Task.isCancelled {
            walk.projectDay(walk.forecast)
        }
        return Array(walk.eco?.log.dropFirst(log.count) ?? [])
    }

    func transferText(_ voyage: WakeVoyage) -> String {
        let title = [voyage.name, voyage.route.title, "Sustainability ledger · closed watches"]
        return (title + log.map { $0.manifest() }).joined(separator: "\n\n")
    }
}
