import Foundation

enum StageVenue: String, Codable, CaseIterable {
    case glass = "Glasshouse", deck = "Promenade", lounge = "Compass room"

    func seats(_ staffing: Int) -> Int {
        let room = self == .glass ? 52 : self == .deck ? 74 : 32
        return min(room, max(0, staffing * 13 + (self == .lounge ? 8 : 0)))
    }

    func open(_ air: HarborAir) -> Bool {
        self != .deck || (air.wind < 22 && air.rain < 60 && air.warmth >= 13)
    }

    func sightlines(_ zone: StageZone, lights: Int) -> Int {
        switch zone {
        case .front: self == .deck ? 93 : 98
        case .center: self == .glass ? 95 : 90
        case .back: min(94, (self == .deck ? 57 : 73) + 5 * lights)
        }
    }

    func hire(runs: Int) -> Int {
        runs > 0 ? (self == .deck ? 8 : self == .glass ? 13 : 6) + 4 * (runs - 1) : 0
    }
}

enum StageTime: String, Codable, CaseIterable {
    case matinee = "15:30", supper = "18:00", night = "21:00", double = "15:30 + 21:00", workshop = "Rehearsal only"
}

enum StageEquipment: String, Codable, CaseIterable {
    case lamps = "Lighting", screens = "Backdrop", mics = "Microphones"

    func wear(_ show: StageShow, lights: Int, runs: Int) -> Int {
        switch self {
        case .lamps: (2 + 3 * lights) * runs
        case .screens: show.brief().rig / 4 * runs
        case .mics: (show.brief().length / 8 + 4) * runs
        }
    }
}

struct StageRig: Codable, Equatable {
    var wear: [StageEquipment: Int] = [:]
    var repair: StageEquipment?
    var extraTech = false
    var lamps = 3
    var captions = true

    func check() throws {
        guard (1...4).contains(lamps), wear.values.allSatisfy({ (0...100).contains($0) }) else {
            throw WakeArchiveFault.invalid
        }
    }

    func condition(_ part: StageEquipment) -> Int {
        min(100, 100 - wear[part, default: 0] + (repair == part ? 55 : 0))
    }

    func lightLevel(_ hands: Int) -> Int {
        min(max(1, hands), lamps, max(1, condition(.lamps) / 20))
    }

    func output(_ show: StageShow, hands: Int) -> Int {
        let dark = max(0, show.brief().lights - lightLevel(hands)) * 10
        let sound = max(0, 60 - condition(.mics)) / (captions ? 3 : 1)
        let scenery = (100 - condition(.screens)) * show.brief().rig / 145
        return max(0, 100 - dark - sound - scenery)
    }

    func workMinutes(_ show: StageShow, crew: Int) -> Int {
        let call = show.brief().rig + 10 * lamps + (captions ? 15 : 0)
        let minutes = call + (repair == nil ? 0 : 55)
        return minutes * 3 / max(1, crew + (extraTech ? 2 : 0))
    }

    func quote(runs: Int) -> Int {
        let overhead = (repair == nil ? 0 : 14) + (extraTech ? 16 : 0)
        return overhead + (lamps * 2 + (captions ? 3 : 0)) * runs
    }

    mutating func strike(_ show: StageShow, runs: Int) {
        for part in StageEquipment.allCases {
            wear[part] = min(100, 100 - condition(part) + part.wear(show, lights: lamps, runs: runs))
        }
        repair = nil
    }

    func repairList(show: StageShow, runs: Int) -> [StageEquipment] {
        let demand = StageEquipment.allCases.map { part in
            (part, wear[part, default: 0] + part.wear(show, lights: lamps, runs: runs))
        }
        return demand.filter { $0.1 >= 50 }.sorted { $0.1 > $1.1 }.map(\.0)
    }
}

struct StageProgram: Codable, Equatable {
    var show: StageShow = .clock
    var time: StageTime = .supper
    var venue: StageVenue = .glass
    var fallback = true
    var rehearsal = 45
    var talk = false
    var rotation = false

    func check() throws {
        guard (0...120).contains(rehearsal), rehearsal.isMultiple(of: 15) else { throw WakeArchiveFault.invalid }
    }

    func starts() -> [Int] {
        switch time {
        case .matinee: [930]
        case .supper: [1080]
        case .night: [1260]
        case .double: [930, 1260]
        case .workshop: []
        }
    }

    func hall(_ air: HarborAir) -> StageVenue? {
        if venue.open(air) { return venue }
        return fallback ? .lounge : nil
    }

    func end(_ start: Int) -> Int {
        start + show.brief().length + (talk ? 25 : 0)
    }

    func rehearsalGain(drilled: Int, preparation: Int) -> Int {
        let curve = Int((Double(drilled) * 6).squareRoot())
        return min(100, preparation + curve + (drilled >= show.brief().length ? 5 : 0))
    }

    func crowdPenalty(party: HotelParty, start: Int) -> Int {
        if end(start) > 1320 && party == .families { return 53 }
        if start < 1000 && party == .couples { return 20 }
        if start == 1080 { return party == .families ? 5 : 13 }
        return 0
    }

    func occupancyClash(_ voyage: WakeVoyage, start: Int, party: HotelParty) -> Int {
        let slot: HotelSlot = start < 1080 ? .afternoon : .evening
        var lost = 0
        if let hotel = voyage.hotel {
            for venue in HotelVenue.allCases {
                let card = hotel.programs.card(venue)
                if card.open && card.slot == slot { lost += card.activity.affinity(party) * 3 }
            }
        }
        if let club = voyage.club, club.league.play, club.plan.clashes(start: start, end: end(start)), ClubConditions(station: club, voyage: voyage, compareStage: false).leagueReady { lost += 12 }
        return min(46, lost)
    }

    func call(_ voyage: WakeVoyage, cast: StageCast, rig: StageRig) -> StageCall {
        let hands = voyage.allocation(for: .entertainment).crew
        let air = HarborAir.sample(voyage, day: voyage.day)
        let setup = rig.workMinutes(show, crew: hands)
        let available = (starts().first ?? 1260) - 780
        let drilled = cast.members.isEmpty ? 0 : min(rehearsal, max(0, available - setup))
        let room = hall(air)
        let valid = !cast.members.isEmpty && room != nil && hands > 0
        let slots = valid ? starts().filter { $0 >= 780 + setup } : []
        return .init(venue: room, weather: air, starts: slots, hands: hands, setup: setup, drill: drilled,
                     seats: room?.seats(hands) ?? 0)
    }
}

struct StageCall {
    let venue: StageVenue?
    let weather: HarborAir
    let starts: [Int]
    let hands, setup, drill, seats: Int

    func warnings(plan: StageProgram, cast: StageCast) -> [String] {
        var list: [String] = []
        if venue == nil { list.append("Open deck closed. Enable the indoor move.") }
        if let venue, venue != plan.venue { list.append("Weather move to \(venue.rawValue). Check the smaller house.") }
        if cast.members.isEmpty { list.append(cast.notice()) }
        if hands == 0 { list.append("Assign crew to Entertainment to open the house.") }
        if let start = plan.starts().first, setup + 780 > start { list.append("Setup runs past the first curtain.") }
        if drill < plan.rehearsal { list.append("Rehearsal trimmed to \(drill) min.") }
        return list
    }

    func timeline(plan: StageProgram) -> [(Int, String)] {
        var rows = [(780, "Load in")]
        if drill > 0 { rows.append((780 + setup, "\(drill) min rehearsal")) }
        for start in starts {
            rows.append((start, plan.show.rawValue))
            rows.append((plan.end(start), "Clear house"))
        }
        return rows
    }
}

extension StageStation {
    /// Let the club count only performances which can open. A late setup can
    /// lose the matinée without canceling the second curtain of a double bill.
    func confirmedBill(_ voyage: WakeVoyage) -> StageProgram? {
        let cast = company.casting(plan.show, load: plan.starts().count)
        let starts = plan.call(voyage, cast: cast, rig: rig).starts
        guard !starts.isEmpty else { return nil }
        var actual = plan
        if plan.time == .double && starts == [1260] { actual.time = .night }
        return actual
    }
}
