import Foundation

enum HotelRequestType: String, CaseIterable, Codable, Identifiable {
    case breakfast = "Breakfast delivery", linen = "Fresh towels", timing = "Service time change", noise = "Quiet cabin request", welcome = "Arrival amenity"
    var id: Self { self }

    var symbol: String {
        switch self {
        case .breakfast: "cup.and.saucer"; case .linen: "basket"; case .timing: "clock.arrow.circlepath"
        case .noise: "speaker.slash"; case .welcome: "gift"
        }
    }
    var leadMinutes: Int {
        switch self { case .breakfast: 16; case .linen: 8; case .timing: 6; case .noise: 18; case .welcome: 12 }
    }
    var materials: Int {
        switch self { case .breakfast: 5; case .linen: 1; case .timing: 0; case .noise: 2; case .welcome: 4 }
    }
    var promise: Int { self == .noise || self == .breakfast ? 1 : 2 }
}

enum HotelRemedy: String, CaseIterable, Codable, Identifiable {
    case service = "Standard service", rush = "Priority delivery", credit = "Courtesy credit", wait = "Hold at desk"
    var id: Self { self }
}

enum HotelDeskOrder: String, CaseIterable, Codable, Identifiable {
    case due = "Due date", short = "Shortest job", impact = "Guest impact"
    var id: Self { self }
}

struct HotelTicket: Codable, Equatable, Identifiable {
    let id: Int
    let day: Int
    let party: HotelParty
    let type: HotelRequestType
    var remedy: HotelRemedy
    var flagged: Bool = false

    func daysWaiting(on today: Int) -> Int { max(0, today - day) }

    func isDue(on today: Int) -> Bool { today - day + 1 >= type.promise }

    func permittedRemedies(on today: Int) -> [HotelRemedy] {
        var choices: [HotelRemedy] = [.service, .rush]
        if isDue(on: today) || type == .noise { choices.append(.credit) }
        choices.append(.wait)
        return choices
    }

    func workRequired() -> Int {
        switch remedy {
        case .service: type.leadMinutes
        case .rush: max(4, type.leadMinutes - 5)
        case .credit: 4
        case .wait: 0
        }
    }

    func charge() -> Int {
        switch remedy {
        case .service: type.materials
        case .rush: type.materials + 4
        case .credit: 9
        case .wait: 0
        }
    }

    func kitsRequested() -> Int {
        type == .linen && (remedy == .service || remedy == .rush) ? 2 : 0
    }

    func reference() -> String { "D\(day) · Ticket \(id % 10 + 1)" }

    func impact(on today: Int) -> Int {
        (isDue(on: today) ? 5 : 0) + min(5, daysWaiting(on: today)) + (type == .noise ? 3 : 0)
    }
}

struct HotelDispatch: Equatable {
    let sent: [Int]
    let availableMinutes: Int
    let usedMinutes: Int
    let kits: Int
    let expense: Int
    let overdue: Int
}

struct HotelGuestDesk: Codable, Equatable {
    private(set) var tickets: [HotelTicket]
    var order: HotelDeskOrder = .due
    private(set) var extraRunner = false

    static func arrivals(on day: Int, voyage: WakeVoyage) -> [HotelTicket] {
        let amount = 2 + HotelSequence.sample(voyage, day: day, stream: 321, count: 2)
        return (0..<amount).map { serial in
            let type = HotelSequence.sample(voyage, day: day, stream: 311 + serial, count: HotelRequestType.allCases.count)
            let party = HotelSequence.sample(voyage, day: day, stream: 340 + serial, count: HotelParty.allCases.count)
            return HotelTicket(id: day * 10 + serial, day: day, party: HotelParty.allCases[party],
                               type: HotelRequestType.allCases[type], remedy: .service)
        }
    }

    func ticket(_ id: Int) -> HotelTicket? { tickets.first { $0.id == id } }

    func allowedToExpedite(_ voyage: WakeVoyage) -> Bool {
        voyage.allocation(for: .crew).crew >= 2 && voyage.allocation(for: .dining).crew > 0
    }

    mutating func reserveRunner(_ enabled: Bool, voyage: WakeVoyage) -> Bool {
        guard extraRunner != enabled, !enabled || allowedToExpedite(voyage) else { return false }
        extraRunner = enabled
        return true
    }

    func runnerTime(_ voyage: WakeVoyage) -> Int {
        let kitchen = voyage.allocation(for: .dining)
        guard kitchen.crew > 0 else { return 0 }
        return kitchen.crew * 5 + min(10, kitchen.budget / 100) + (extraRunner && allowedToExpedite(voyage) ? 16 : 0)
    }

    func sortedTickets(on today: Int) -> [HotelTicket] {
        tickets.sorted { left, right in
            if left.flagged != right.flagged { return left.flagged }
            switch order {
            case .due:
                let a = left.day + left.type.promise, b = right.day + right.type.promise
                if a != b { return a < b }
            case .short:
                if left.workRequired() != right.workRequired() { return left.workRequired() < right.workRequired() }
            case .impact:
                if left.impact(on: today) != right.impact(on: today) { return left.impact(on: today) > right.impact(on: today) }
            }
            return left.id < right.id
        }
    }

    mutating func chooseRemedy(_ remedy: HotelRemedy, for id: Int, today: Int) -> Bool {
        guard let index = tickets.firstIndex(where: { $0.id == id }),
              tickets[index].remedy != remedy, tickets[index].permittedRemedies(on: today).contains(remedy) else { return false }
        tickets[index].remedy = remedy
        return true
    }

    mutating func markPriority(_ id: Int) -> Bool {
        guard let index = tickets.firstIndex(where: { $0.id == id }),
              tickets[index].flagged || tickets.filter(\.flagged).count < 2 else { return false }
        tickets[index].flagged.toggle()
        return true
    }

    func dispatch(_ voyage: WakeVoyage, availableLinen: Int, trayMinutes: Int) -> HotelDispatch {
        let minutes = max(0, runnerTime(voyage) - trayMinutes)
        var used = 0, kits = 0, cost = extraRunner && allowedToExpedite(voyage) ? 5 : 0
        var sent: [Int] = []
        for ticket in sortedTickets(on: voyage.day) where ticket.remedy != .wait {
            guard used + ticket.workRequired() <= minutes, kits + ticket.kitsRequested() <= availableLinen else { continue }
            used += ticket.workRequired()
            kits += ticket.kitsRequested()
            cost += ticket.charge()
            sent.append(ticket.id)
        }
        let overdue = tickets.filter { !sent.contains($0.id) && $0.isDue(on: voyage.day) }.count
        return HotelDispatch(sent: sent, availableMinutes: minutes, usedMinutes: used, kits: kits, expense: cost, overdue: overdue)
    }

    func countOpen(for party: HotelParty) -> Int { tickets.filter { $0.party == party }.count }

    func guestsServed(_ party: HotelParty, by plan: HotelDispatch) -> Int {
        tickets.filter { $0.party == party && plan.sent.contains($0.id) }.count
    }

    func heldReason(_ ticket: HotelTicket, plan: HotelDispatch, linen: Int) -> String {
        if plan.sent.contains(ticket.id) { return "Scheduled this watch" }
        if ticket.remedy == .wait { return "Held by the guest desk" }
        if ticket.kitsRequested() > linen - plan.kits { return "Waiting for clean linen" }
        return plan.availableMinutes - plan.usedMinutes < ticket.workRequired() ? "Waiting for runner time" : "In the queue"
    }

    mutating func carryForward(_ plan: HotelDispatch, voyage: WakeVoyage) {
        tickets.removeAll { plan.sent.contains($0.id) }
        if voyage.day < voyage.days {
            tickets.append(contentsOf: Self.arrivals(on: voyage.day + 1, voyage: voyage).prefix(12 - tickets.count))
        }
        extraRunner = false
    }

    func checkRequests(_ voyage: WakeVoyage, through lastArrivalDay: Int) throws {
        guard tickets.count <= 12, Set(tickets.map(\.id)).count == tickets.count, tickets.filter(\.flagged).count <= 2 else {
            throw WakeArchiveFault.invalid
        }
        for item in tickets {
            guard (1...lastArrivalDay).contains(item.day),
                  (0...2).contains(item.id % 10), item.id / 10 == item.day,
                  let original = Self.arrivals(on: item.day, voyage: voyage).first(where: { $0.id == item.id }),
                  item.type == original.type, item.party == original.party,
                  item.permittedRemedies(on: max(item.day, voyage.day)).contains(item.remedy) else { throw WakeArchiveFault.invalid }
        }
    }
}
