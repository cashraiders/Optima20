import Foundation

enum PressReader: String, Codable, CaseIterable, Identifiable {
    case explorer = "Explorers", family = "Families", enthusiast = "Enthusiasts", regular = "Regulars"
    var id: Self { self }

    var guests: Int {
        switch self { case .explorer: 90; case .family: 80; case .enthusiast: 60; case .regular: 70 }
    }

    func favorites() -> [PressBeat] {
        switch self {
        case .explorer: [.port, .travel, .forecast]
        case .family: [.sport, .table, .forecast]
        case .enthusiast: [.science, .backstage, .travel]
        case .regular: [.people, .table, .port]
        }
    }

    func interest(in run: PressRun) -> Int {
        let pages = run.published()
        guard let lead = pages.first else { return 0 }
        let preferences = favorites()
        let matched = pages.filter { preferences.contains($0.id) }
        let highlight = preferences.contains(lead.id) ? 14 : 0
        let photo = matched.contains(where: { $0.pitch.photo }) ? 6 : 0
        return min(100, run.editScore() / 2 + 15 * matched.count + highlight + photo)
    }

    func requested(_ run: PressRun, loyal: Int) -> Int {
        let rate = interest(in: run)
        guard rate > 0 else { return 0 }
        let other = (guests - loyal) * (rate + run.brief.mood / 8) / 115
        return min(guests, loyal + other)
    }

    func digitalCapacity(_ brief: PressBrief) -> Int {
        let ratio = switch self {
        case .explorer: brief.call.alongside ? 35 : 60
        case .family: 28
        case .enthusiast: 70
        case .regular: 15
        }
        return guests * ratio / 100
    }

    func passAlong(_ copies: Int) -> Int {
        switch self {
        case .family: copies * 2
        case .regular: copies * 4 / 3
        default: copies
        }
    }

    func nextSubscribers(old: Int, reads: Int, quality: Int) -> Int {
        let returning = min(old, reads)
        let retained = returning * (quality > 50 ? 96 : 72) / 100
        let recruits = max(0, reads - returning) * quality / 250
        return min(guests, retained + recruits)
    }
}

struct PressDelivery: Codable, Equatable {
    var copies = 110
    var pickup = 160
    var digital = true
    var door = true
    var priority = PressReader.allCases
    var paper = 440

    func verify() throws {
        guard (0...240).contains(copies), copies.isMultiple(of: 10),
              (0...600).contains(pickup), pickup.isMultiple(of: 20), (0...1200).contains(paper),
              priority.count == PressReader.allCases.count, Set(priority) == Set(PressReader.allCases)
        else { throw WakeArchiveFault.invalid }
    }

    mutating func givePriority(to group: PressReader) {
        priority.removeAll { $0 == group }
        priority.insert(group, at: 0)
    }

    func restock(_ brief: PressBrief) -> Int {
        brief.call.alongside ? min(1200 - paper, pickup) : 0
    }

    func printLimit(_ run: PressRun) -> Int {
        min((paper + restock(run.brief)) / run.lineup.page.stockPerCopy(), 240)
    }

    func distributionSlots(_ brief: PressBrief) -> Int {
        let rack = brief.call.alongside ? 55 : 85
        return rack + (door ? min(160, brief.cabin * 20) : 0)
    }

    func orderToCover(_ lineup: PressLineup, watches: Int) -> Int {
        let need = max(0, watches * copies * lineup.page.stockPerCopy() - paper)
        return min(600, (need + 19) / 20 * 20)
    }

    func expense(_ brief: PressBrief, printed: Int) -> Int {
        (restock(brief) + 39) / 40 + (printed + 9) / 10 + (digital ? 7 : 0) + (door && printed > 0 ? 8 : 0)
    }
}

struct ReaderTally: Codable, Equatable, Identifiable {
    let reader: PressReader
    let demand, digital, copies, reads, satisfaction, returning: Int
    var id: PressReader { reader }

    func verify() throws {
        guard (0...reader.guests).contains(demand), (0...demand).contains(digital),
              (0...(demand - digital)).contains(copies), reads == min(demand, digital + reader.passAlong(copies)),
              (0...100).contains(satisfaction), (0...reads).contains(returning)
        else { throw WakeArchiveFault.invalid }
    }

    func servedPercent() -> Int {
        demand == 0 ? 0 : reads * 100 / demand
    }

    func missed() -> Int {
        max(0, demand - reads)
    }
}

struct CirculationRun {
    let printCount, stockLeft, deliveredStock, remainder, digitalLeft: Int
    let groups: [ReaderTally]

    init(run: PressRun, delivery: PressDelivery, subscribers: [PressReader:Int]) {
        deliveredStock = delivery.restock(run.brief)
        printCount = run.columns == 0 ? 0 : min(delivery.copies, delivery.printLimit(run))
        stockLeft = delivery.paper + deliveredStock - printCount * run.lineup.page.stockPerCopy()
        var printSlots = min(printCount, delivery.distributionSlots(run.brief))
        var screens = delivery.digital ? 100 : 0
        var results: [ReaderTally] = []
        for group in delivery.priority {
            let loyal = subscribers[group, default: 0]
            let demand = group.requested(run, loyal: loyal)
            let digital = min(demand, screens, group.digitalCapacity(run.brief))
            let quantity = Self.allocate(group, requests: demand - digital, copies: printSlots)
            let reads = min(demand, digital + group.passAlong(quantity))
            let satisfaction = group.interest(in: run)
            let retained = group.nextSubscribers(old: loyal, reads: reads, quality: satisfaction)
            results.append(.init(reader: group, demand: demand, digital: digital, copies: quantity, reads: reads,
                                 satisfaction: satisfaction, returning: retained))
            screens -= digital
            printSlots -= quantity
        }
        remainder = printCount - results.reduce(0) { $0 + $1.copies }
        digitalLeft = screens
        groups = results
    }

    private static func allocate(_ group: PressReader, requests: Int, copies: Int) -> Int {
        var low = 0, high = min(requests, copies)
        while low < high {
            let midpoint = (low + high) / 2
            if group.passAlong(midpoint) < requests { low = midpoint + 1 } else { high = midpoint }
        }
        return low
    }

    func nextList() -> [PressReader:Int] {
        Dictionary(uniqueKeysWithValues: groups.map { ($0.reader, $0.returning) })
    }

    func lostReaders() -> Int {
        groups.reduce(0) { $0 + $1.missed() }
    }

    func limitingFactor(_ run: PressRun, plan: PressDelivery) -> String {
        if run.columns == 0 { return "No copy cleared the desk. Shorten a story or change the crew." }
        if lostReaders() == 0 { return remainder == 0 ? "Every request filled." : "Reduce the print run to save \(remainder) copies." }
        if printCount < plan.copies { return "Paper ran out. Order stock for the next port." }
        if remainder > 0 { return "Collection slots filled. Try cabin delivery or a digital edition." }
        if !plan.digital { return "Enable screens to reach more readers." }
        return "Try a larger run or move a group up the list."
    }
}

