import Foundation

/// A separate touring company performs in the Glasshouse and on the promenade.
/// Guest services runs the Meridia Theater, competing for the same guests.
enum StageShow: String, Codable, CaseIterable {
    case clock = "The Tide Clock", mist = "Fjord shadows", cafe = "Midnight café"
    case circus = "Harbor circus", tale = "Letters from Rhodes", dance = "Ribbon coast"

    func brief() -> (lead: StageRole, appeal: HotelParty, length: Int, rig: Int, lights: Int) {
        switch self {
        case .clock: (.story, .families, 50, 20, 2)
        case .mist: (.movement, .explorers, 65, 50, 4)
        case .cafe: (.comic, .couples, 45, 10, 1)
        case .circus: (.comic, .families, 60, 55, 3)
        case .tale: (.story, .explorers, 70, 25, 2)
        case .dance: (.movement, .leisure, 55, 40, 4)
        }
    }

    func localDraw(_ route: WakeRoute) -> Int {
        switch (self, route) {
        case (.mist, .nordic), (.tale, .aegean), (.cafe, .riviera), (.dance, .adriatic): 17
        case (.circus, _), (.clock, _): 5
        default: 0
        }
    }

    func affinity(_ party: HotelParty) -> Int {
        if brief().appeal == party { return 85 }
        return switch (self, party) {
        case (.cafe, .families), (.circus, .couples), (.mist, .families): 21
        case (.dance, .couples), (.tale, .leisure), (.clock, .explorers): 62
        default: 44
        }
    }

    func workload(_ role: StageRole) -> Int {
        let base = brief().length / 5 + (role == .movement ? 4 : 0)
        return base + (role == brief().lead ? 9 : 0)
    }

    func rights(_ runs: Int, repeats: Int) -> Int {
        guard runs > 0 else { return 0 }
        return max(5, 6 + brief().rig / 6 - repeats * 2) + (runs - 1) * 5
    }
}

enum StageRole: String, Codable, CaseIterable {
    case story = "Narrator", comic = "Comedian", movement = "Dancer"
}

enum StageArtist: String, CaseIterable, Codable {
    case li = "Li", ari = "Ari", mae = "Mae", noor = "Noor", ben = "Ben", kai = "Kai"

    func aptitude(_ role: StageRole) -> Int {
        switch (self, role) {
        case (.li, .movement), (.ari, .story), (.mae, .comic): 85
        case (.noor, .story), (.ben, .movement), (.kai, .comic): 79
        case (.li, .story), (.noor, .comic), (.kai, .movement), (.ari, .comic),
             (.mae, .movement), (.ben, .story): 70
        default: 53
        }
    }
}

struct StagePlayer: Codable, Equatable {
    var strain: Int
    var lessons: [StageRole: Int] = [:]
    var rest = false

    func check() throws {
        guard (0...100).contains(strain), lessons.values.allSatisfy({ (0...15).contains($0) }) else {
            throw WakeArchiveFault.invalid
        }
    }

    func perform(_ person: StageArtist, as role: StageRole, load: Int) -> Int {
        let strength = person.aptitude(role) + lessons[role, default: 0]
        return max(0, strength - strain / 4 - max(0, strain + load - 80) / 2)
    }

    mutating func train(_ role: StageRole, minutes: Int, lead: Bool) {
        let lesson = minutes / 20 + (lead ? 1 : 0)
        lessons[role] = min(15, lessons[role, default: 0] + lesson)
    }

    mutating func finish(load: Int, physio: Bool) {
        let recovery = (load == 0 ? 36 : 16) + (physio ? 8 : 0)
        strain = min(100, max(0, strain + load - recovery))
        rest = false
    }
}

struct StageCompany: Codable, Equatable {
    var people: [StageArtist: StagePlayer]
    var requests: [StageRole: StageArtist] = [:]
    var care = false
    var coaching: StageRole = .story

    static func board(_ voyage: WakeVoyage) -> Self {
        var people: [StageArtist: StagePlayer] = [:]
        for (index, person) in StageArtist.allCases.enumerated() {
            people[person] = .init(strain: HotelSequence.sample(voyage, day: 0, stream: 511 + index, count: 28))
        }
        return Self(people: people)
    }

    func check() throws {
        guard people.count == StageArtist.allCases.count, Set(requests.values).count == requests.count,
              requests.values.allSatisfy({ people[$0]?.rest == false }) else { throw WakeArchiveFault.invalid }
        try people.values.forEach { try $0.check() }
    }

    func job(_ person: StageArtist) -> StageRole? {
        StageRole.allCases.first { requests[$0] == person }
    }

    mutating func request(_ person: StageArtist?, as role: StageRole) {
        if let person {
            people[person]?.rest = false
            if let previous = job(person) { requests[previous] = requests[role] }
        }
        requests[role] = person
    }

    mutating func dayOff(_ person: StageArtist, enabled: Bool) {
        people[person]?.rest = enabled
        if enabled, let role = job(person) { requests[role] = nil }
    }

    func available(_ role: StageRole) -> [StageArtist] {
        if let chosen = requests[role] { return [chosen] }
        return StageArtist.allCases.filter { people[$0]?.rest == false && job($0) == nil }
    }

    func casting(_ show: StageShow, load: Int) -> StageCast {
        // Six artists yield at most 120 complete lineups. Fixed roles reserve their artist.
        var best = StageCast()
        var choices: [StageRole: [(StageArtist, Int)]] = [:]
        for role in StageRole.allCases {
            choices[role] = available(role).map { artist in
                let score = people[artist]?.perform(artist, as: role, load: show.workload(role) * load) ?? 0
                return (artist, score)
            }
        }
        for a in choices[.story] ?? [] {
            for b in choices[.comic] ?? [] where b.0 != a.0 {
                for c in choices[.movement] ?? [] where c.0 != a.0 && c.0 != b.0 {
                    let lead = show.brief().lead
                    let total = a.1 + b.1 + c.1 + (lead == .story ? a.1 : lead == .comic ? b.1 : c.1)
                    if best.members.isEmpty || total > best.points {
                        best = StageCast(members: [.story: a.0, .comic: b.0, .movement: c.0], points: total)
                    }
                }
            }
        }
        return best
    }

    func relief(_ person: StageArtist, cast: StageCast, plan: StageProgram) -> StageArtist? {
        guard let role = cast.role(of: person) else { return nil }
        let load = plan.show.workload(role) * plan.starts().count
        let bench = StageArtist.allCases.filter { cast.role(of: $0) == nil && people[$0]?.rest == false }
        return bench.max {
            (people[$0]?.perform($0, as: role, load: load) ?? 0) < (people[$1]?.perform($1, as: role, load: load) ?? 0)
        }
    }

    mutating func finish(_ cast: StageCast, plan: StageProgram, runs: Int, drilled: Int) {
        for person in StageArtist.allCases {
            var load = 0
            if let role = cast.role(of: person) {
                load = plan.show.workload(role) * runs + drilled / 5
                people[person]?.train(role, minutes: drilled + (coaching == role ? 15 : 0),
                                      lead: runs > 0 && plan.show.brief().lead == role)
            }
            people[person]?.finish(load: load, physio: care)
        }
        requests.removeAll()
    }

    func fatigueOrder() -> [StageArtist] {
        StageArtist.allCases.sorted { (people[$0]?.strain ?? 0) > (people[$1]?.strain ?? 0) }
    }
}

struct StageCast {
    var members: [StageRole: StageArtist] = [:]
    var points = 0

    func role(of person: StageArtist) -> StageRole? {
        members.first(where: { $0.value == person })?.key
    }

    func notice() -> String {
        if members.isEmpty { return "No complete lineup. Release players from rest." }
        return StageRole.allCases.compactMap { members[$0]?.rawValue }.joined(separator: " · ")
    }
}
