import Foundation

struct NewsClip: Codable, Equatable, Identifiable {
    let pitch: PressPitch
    let title, story: String
    let quality: Int
    var id: PressBeat { pitch.beat }

    func verify() throws {
        guard (1...140).contains(title.count), (1...320).contains(story.count),
              (0...100).contains(quality) else { throw WakeArchiveFault.invalid }
    }

    func byline() -> String {
        let photo = pitch.photo ? " · Photo feature" : ""
        return "\(pitch.beat.rawValue) · \(pitch.writer.rawValue)\(photo)"
    }
}

struct PressIssue: Codable, Equatable, Identifiable {
    let day: Int
    let port: String
    let page: PressPage
    let clips: [NewsClip]
    let readers: [ReaderTally]
    let printed, unused, paperLeft, supplied, expense, held: Int
    var id: Int { day }

    init(_ run: PressRun, delivery: PressDelivery, distribution: CirculationRun) {
        let brief = run.brief
        day = brief.day
        port = brief.call.portName()
        page = run.lineup.page
        clips = run.published().map { proof in
            NewsClip(pitch: proof.pitch, title: proof.id.headline(brief),
                     story: proof.id.copy(brief), quality: proof.quality)
        }
        readers = distribution.groups
        printed = distribution.printCount
        unused = distribution.remainder
        supplied = distribution.deliveredStock
        paperLeft = distribution.stockLeft
        held = run.proofs.count - clips.count
        expense = min(180, run.bylineCost() + delivery.expense(brief, printed: distribution.printCount))
    }

    func verify(day number: Int, opening: Int, voyage: WakeVoyage) throws {
        guard day == number, (1...48).contains(port.count), (0...6).contains(held), (1...6).contains(clips.count + held),
              Set(clips.map(\.id)).count == clips.count,
              clips.reduce(0, { $0 + $1.pitch.space() }) <= page.columns,
              readers.count == PressReader.allCases.count, Set(readers.map(\.id)) == Set(PressReader.allCases),
              (0...240).contains(printed), (0...printed).contains(unused), (0...180).contains(expense),
              (0...600).contains(supplied), voyage.isPortCall(day: day) || supplied == 0,
              opening + supplied <= 1200, (0...1200).contains(paperLeft),
              opening + supplied - printed * page.stockPerCopy() == paperLeft
        else { throw WakeArchiveFault.invalid }
        try clips.forEach { try $0.verify() }
        try readers.forEach { try $0.verify() }
        guard readers.reduce(0, { $0 + $1.copies }) == printed - unused,
              digitalReach() <= 100, !clips.isEmpty || (printed == 0 && audience() == 0)
        else { throw WakeArchiveFault.invalid }
    }

    func digitalReach() -> Int {
        readers.reduce(0) { $0 + $1.digital }
    }

    func audience() -> Int {
        readers.reduce(0) { $0 + $1.reads }
    }

    func circulation() -> Int {
        readers.reduce(0) { $0 + $1.returning }
    }

    func approval() -> Int {
        let weighted = readers.reduce(0) { $0 + $1.satisfaction * $1.reads }
        return weighted / max(1, audience())
    }

    func impact() -> Int {
        guard !clips.isEmpty else { return -3 }
        let delighted = audience() * approval() / 100
        switch delighted {
        case 150...: return 2
        case 95...: return 1
        case 55...: return 0
        case 25...: return -1
        default: return -2
        }
    }

    func stationQuote() -> StationOutcome {
        let line = clips.isEmpty ? "No edition" : "\(clips.count) stories · \(audience()) readers · \(unused) copies left"
        return .init(cost: expense, mood: impact(), summary: line)
    }

    func asText(voyage: String) -> String {
        var lines = ["THE WAKE · \(voyage)", "No. \(day)   /   \(port)"]
        for clip in clips {
            lines.append("\n" + clip.title)
            lines.append(clip.byline())
            lines.append(clip.story)
        }
        if clips.isEmpty { lines.append("The issue was held at the desk.") }
        lines.append("\nSimulated shipboard newspaper · Wake Ledger")
        return lines.joined(separator: "\n")
    }

    func includes(_ beat: PressBeat?, query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let beat, !clips.contains(where: { $0.id == beat }) { return false }
        if term.isEmpty || port.localizedCaseInsensitiveContains(term) { return true }
        return clips.contains {
            $0.title.localizedCaseInsensitiveContains(term) || $0.story.localizedCaseInsensitiveContains(term)
            || $0.byline().localizedCaseInsensitiveContains(term)
        }
    }
}

struct PressEdition {
    let run: PressRun
    let distribution: CirculationRun
    let issue: PressIssue

    init(station: PressStation, brief: PressBrief) {
        run = PressRun(station.lineup, brief: brief, load: station.load, recent: station.recent())
        distribution = CirculationRun(run: run, delivery: station.delivery, subscribers: station.subscribers)
        issue = PressIssue(run, delivery: station.delivery, distribution: distribution)
    }

    func feedback(plan: PressDelivery) -> [String] {
        var advice = [distribution.limitingFactor(run, plan: plan)]
        if issue.held > 0 { advice.append("Held stories · \(issue.held). Reassign the writer or cut to fit.") }
        let spent = run.overnight().filter { $0.value > 3 }.map(\.key.rawValue).sorted()
        if !spent.isEmpty { advice.append("Allow a lighter shift tomorrow for " + spent.joined(separator: ", ") + ".") }
        if issue.approval() < 55 { advice.append("Readers want more variety. Try a new lead.") }
        return advice
    }
}

struct PressStation: StationProgram {
    var lineup: PressLineup
    var delivery = PressDelivery()
    var load: [PressWriter: Int] = [:]
    var subscribers: [PressReader:Int] = [:]
    var log: [PressIssue] = []

    static func initial(_ voyage: WakeVoyage) -> Self {
        let port = voyage.isPortCall(day: voyage.day)
        let pitches: [PressPitch] = [
            .init(beat: port ? .port : .travel, writer: .anwar, length: .column, photo: true),
            .init(beat: .table, writer: .lucia, length: .column, photo: false),
            .init(beat: .forecast, writer: .cam, length: .brief, photo: false),
            .init(beat: .sport, writer: .lee, length: .column, photo: true)
        ]
        return Self(lineup: .init(pitches: pitches))
    }

    func validate(for voyage: WakeVoyage) throws {
        try delivery.verify()
        try lineup.checkPlan()
        let watches = voyage.isComplete ? voyage.days : voyage.day - 1
        guard log.count <= watches, load.values.allSatisfy({ (0...6).contains($0) }),
              subscribers.allSatisfy({ (0...$0.key.guests).contains($0.value) })
        else { throw WakeArchiveFault.invalid }
        var stock = PressDelivery().paper
        for (index, issue) in log.enumerated() {
            try issue.verify(day: watches - log.count + index + 1, opening: stock, voyage: voyage)
            stock = issue.paperLeft
        }
        let expected = Dictionary(uniqueKeysWithValues: (log.last?.readers ?? []).map { ($0.id, $0.returning) })
        guard delivery.paper == stock, subscribers == expected,
              load.count == (log.isEmpty ? 0 : PressWriter.allCases.count) else { throw WakeArchiveFault.invalid }
    }

    func recent() -> [PressBeat] {
        log.suffix(2).flatMap { $0.clips.map(\.id) }
    }

    func outcome(for voyage: WakeVoyage) -> StationOutcome {
        let issue = PressEdition(station: self, brief: PressBrief(voyage)).issue
        return issue.stationQuote()
    }

    mutating func close(_ voyage: WakeVoyage) {
        let edition = PressEdition(station: self, brief: PressBrief(voyage))
        delivery.paper = edition.issue.paperLeft
        load = edition.run.overnight()
        subscribers = edition.distribution.nextList()
        log.append(edition.issue)
    }

    mutating func apply(_ option: PressCandidate) {
        lineup = option.lineup
        delivery.copies = option.copies
        delivery.digital = option.digital
        delivery.door = option.door
    }
}

