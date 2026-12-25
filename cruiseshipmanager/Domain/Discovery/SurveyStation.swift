import Foundation

struct SurveyDay: Codable, Equatable, Identifiable {
    let day: Int
    let finds: [SurveyFind]
    let accepted: [Int]
    let processed: [Int]
    let shown: [Int]
    let classes: Int, gallery: Int, rating: Int, ran: Int, charge: Int
    let closing: SurveyKit
    var id: Int { day }

    func verify() throws {
        guard (1...14).contains(day), finds.count <= 3,
              Set(finds.map(\.slot)).count == finds.count, finds.allSatisfy({ $0.day == day }),
              (0...3).contains(ran), ran >= finds.count, (0...84).contains(classes),
              (0...80).contains(gallery), (0...100).contains(rating), (0...180).contains(charge),
              shown.count <= 6, processed.count <= 42, accepted.count <= processed.count,
              Set(accepted).count == accepted.count, Set(processed).count == processed.count,
              Set(shown).count == shown.count, Set(accepted).isSubset(of: Set(processed)),
              !shown.isEmpty || gallery + rating == 0 else { throw WakeArchiveFault.invalid }
        try closing.check()
        try finds.forEach { try $0.verify() }
    }

    func mood() -> Int {
        let reach = classes + gallery
        if ran == 0 && gallery == 0 { return -2 }
        if reach >= 65 && rating >= 70 { return 2 }
        if reach >= 34 && !accepted.isEmpty { return 1 }
        return reach < 14 ? -1 : 0
    }

    func summary() -> StationOutcome {
        let text = "\(finds.count) finds, \(accepted.count) approved. \(classes) field visits and \(gallery) gallery visits."
        return StationOutcome(cost: charge, mood: mood(), summary: text)
    }

    func headline() -> String {
        if rating >= 90 && gallery > 0 { return "Exhibition highlight" }
        if accepted.count > finds.count { return "Lab backlog reduced" }
        if ran == 0 { return "No fieldwork" }
        return finds.isEmpty ? "No sightings" : "\(finds.count) field records"
    }

    func contents(_ collection: [SurveyFind]) -> [SurveyFind] {
        shown.compactMap { id in collection.first { $0.id == id } }
    }
}

struct SurveyLibrary {
    var published: [SurveyFind] = []
    var pending: [SurveyFind] = []
    var recentlyShown: Set<Int> = []

    mutating func record(_ day: SurveyDay) {
        pending.append(contentsOf: day.finds)
        published.append(contentsOf: pending.filter { day.accepted.contains($0.id) })
        pending.removeAll { day.processed.contains($0.id) }
        recentlyShown = Set(day.shown)
    }

    mutating func verifyAndRecord(_ day: SurveyDay) throws {
        try day.verify()
        let available = pending + day.finds
        guard Set(day.processed).isSubset(of: Set(available.map(\.id))),
              !available.contains(where: { $0.expired(on: day.day) && (!day.processed.contains($0.id) || day.accepted.contains($0.id)) })
        else { throw WakeArchiveFault.invalid }
        record(day)
        guard recentlyShown.isSubset(of: Set(published.map(\.id))) else { throw WakeArchiveFault.invalid }
    }
}

enum SurveyGoal: String, CaseIterable, Codable {
    case species = "Complete the atlas", landmark = "Route highlights", verify = "Second opinions"
    case reach = "Guest outreach", archive = "Exhibition quality"

    func units() -> String {
        switch self {
        case .species: "different groups"
        case .landmark: "route highlights"
        case .verify: "groups with multiple methods"
        case .reach: "guest visits"
        case .archive: "shows rated 80+"
        }
    }

    func target(days: Int) -> Int {
        switch self {
        case .species: min(6, days * 2)
        case .landmark: min(2, days + 1)
        case .verify: min(3, max(1, days / 2))
        case .reach: days * 55
        case .archive: max(1, days / 2)
        }
    }

    func score(_ atlas: SurveyAtlas, log: [SurveyDay]) -> Int {
        switch self {
        case .species: atlas.richness()
        case .landmark: atlas.routeHighlights().count
        case .verify: atlas.paired().count
        case .reach: log.reduce(0) { $0 + $1.classes + $1.gallery }
        case .archive: log.filter { $0.rating >= 80 && $0.gallery > 0 }.count
        }
    }

    func candidates(_ atlas: SurveyAtlas) -> [SurveyKind] {
        switch self {
        case .species: return atlas.missing()
        case .landmark: return atlas.missing().filter { $0.featured(atlas.route) }
        case .verify: return SurveyKind.allCases.filter { kind in
            SurveyMethod.allCases.filter { $0.candidates().contains(kind) }.count > 1 && !atlas.paired().contains(kind)
        }
        case .reach: return [.seabird, .shoal, .cetacean]
        case .archive: return SurveyKind.allCases.filter { (atlas.best($0)?.quality ?? 0) < 80 }
        }
    }

    func progress(_ atlas: SurveyAtlas, log: [SurveyDay], days: Int) -> String {
        let value = score(atlas, log: log)
        let goal = target(days: days)
        let suffix = value >= goal ? " · earned" : ""
        return "\(value)/\(goal) \(units())\(suffix)"
    }
}

struct SurveyProgram: Codable, Equatable {
    var sessions: [SurveySession]
    var supply = SurveySupply()
    var bench = SurveyBench()
    var gallery = SurveyGallery()
    var goal = SurveyGoal.species

    func verify(_ library: SurveyLibrary) throws {
        guard sessions.map(\.slot) == SurveySlot.allCases, sessions.allSatisfy({ $0.valid() }) else { throw WakeArchiveFault.invalid }
        try supply.validate()
        try gallery.verify(available: Set(library.published.map(\.id)))
        try bench.verify()
        if let priority = bench.expedite, !library.pending.contains(where: { $0.id == priority }) { throw WakeArchiveFault.invalid }
    }

    func run(_ field: SurveyField, gear: SurveyKit, library: SurveyLibrary) -> SurveyShift {
        var tools = gear
        let equipment = tools.load(supply, field: field)
        let runs = sessions.map { SurveyRun.conduct($0, field: field, gear: &tools, supply: supply) }
        let items = runs.compactMap(\.find)
        let work = bench.review(library.pending + items, field: field, known: Set(library.published.map(\.kind)))
        let pieces = gallery.curate(library.published + work.approved, field: field, repeated: library.recentlyShown)
        let fee = equipment + runs.reduce(0) { $0 + $1.fee } + gallery.quote(pieces) + bench.price()
        let row = SurveyDay(day: field.day, finds: items, accepted: work.approved.map(\.id), processed: work.completed(),
                            shown: pieces.map(\.id), classes: runs.reduce(0) { $0 + $1.attendees },
                            gallery: gallery.visitors(pieces, field: field), rating: gallery.quality(pieces, repeated: library.recentlyShown),
                            ran: runs.filter { $0.actual != nil }.count, charge: min(180, fee), closing: tools)
        return SurveyShift(runs: runs, review: work, pieces: pieces, record: row, equipment: equipment)
    }

    mutating func planFocus(_ kind: SurveyKind, field: SurveyField) {
        guard let slot = field.bestSlot(for: kind), let i = sessions.firstIndex(where: { $0.slot == slot }) else { return }
        sessions[i].focus(kind)
    }

    mutating func addressGaps(_ field: SurveyField, atlas: SurveyAtlas) {
        var remaining = goal.candidates(atlas)
        for i in sessions.indices {
            let slot = sessions[i].slot
            let usable = remaining.filter { $0.preferred(slot).limit(field) == nil }
            guard let target = usable.max(by: { field.prevalence($0, slot: slot) < field.prevalence($1, slot: slot) }) else { continue }
            sessions[i].focus(target)
            if goal == .verify {
                let prior = Set(atlas.findings.filter { $0.kind == target }.map(\.method))
                if let method = SurveyMethod.allCases.first(where: { !prior.contains($0) && $0.candidates().contains(target) && $0.limit(field) == nil }) {
                    sessions[i].method = method
                }
            }
            remaining.removeAll { $0 == target }
        }
    }
}

struct SurveyShift {
    let runs: [SurveyRun], review: SurveyReview, pieces: [SurveyFind], record: SurveyDay
    let equipment: Int

    func bottleneck(_ field: SurveyField) -> String {
        if let blocked = runs.first(where: { $0.actual == nil && $0.requested.blocks > 0 }) {
            return "\(blocked.id.rawValue) blocked · \(blocked.notice ?? "Review field plan")"
        }
        if !review.atRisk(day: field.day).isEmpty { return "Records expire after this watch. Add review time." }
        if pieces.isEmpty { return "No exhibits yet. Check the review threshold." }
        if let busiest = runs.max(by: { $0.seatsMissed(field) < $1.seatsMissed(field) }), busiest.seatsMissed(field) > 0 {
            return "\(busiest.id.rawValue) · \(busiest.seatsMissed(field)) visitors on standby"
        }
        return "All scheduled field visits fit."
    }

    func handover(_ field: SurveyField) -> String {
        let lines = runs.map { "\($0.id.rawValue) · \($0.report(field.route))" }
        return (["Day \(field.day) · \(record.headline())"] + lines + [record.summary().summary]).joined(separator: "\n")
    }
}

struct SurveyStation: StationProgram {
    let entered: Int
    var program: SurveyProgram
    private(set) var log: [SurveyDay] = []

    static func initial(_ voyage: WakeVoyage) -> Self {
        let field = SurveyField(voyage)
        let sessions = SurveySlot.allCases.map { slot in
            let tool: SurveyMethod = slot == .dawn ? .camera : (slot == .noon ? .scope : .slide)
            return SurveySession(slot: slot, method: tool, target: field.strongest(tool, slot: slot) ?? .micro)
        }
        return Self(entered: voyage.day, program: SurveyProgram(sessions: sessions))
    }

    func validate(for voyage: WakeVoyage) throws {
        guard (3...14).contains(voyage.days), (1...voyage.days).contains(voyage.day),
              (1...voyage.day).contains(entered), log.count == voyage.day - entered + (voyage.isComplete ? 1 : 0)
        else { throw WakeArchiveFault.invalid }
        var library = SurveyLibrary()
        for (index, row) in log.enumerated() {
            guard row.day == entered + index else { throw WakeArchiveFault.invalid }
            try library.verifyAndRecord(row)
        }
        try program.verify(library)
    }

    func library() -> SurveyLibrary {
        log.reduce(into: SurveyLibrary()) { $0.record($1) }
    }

    func forecast(_ field: SurveyField) -> SurveyShift {
        program.run(field, gear: log.last?.closing ?? SurveyKit(), library: library())
    }

    func outcome(for voyage: WakeVoyage) -> StationOutcome {
        guard !voyage.isComplete, voyage.day == entered + log.count else {
            return StationOutcome(cost: 0, mood: 0, summary: "Discovery lab closed.")
        }
        return forecast(SurveyField(voyage)).record.summary()
    }

    mutating func close(_ voyage: WakeVoyage) {
        guard !voyage.isComplete, voyage.day == entered + log.count else { return }
        let row = forecast(SurveyField(voyage)).record
        log.append(row)
        program.bench.expedite = nil
    }
}
