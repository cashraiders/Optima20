import Foundation

enum ClubTeam: String, CaseIterable, Codable {
    case red = "Kites", green = "Terns", blue = "Otters", white = "Gulls", gold = "Lynx", black = "Orcas"

    func roster() -> [Int] {
        let start = (Self.allCases.firstIndex(of: self) ?? 0) * 5
        return Array(start..<(start + 5))
    }

    func report(_ games: [ClubGame]) -> ClubStanding {
        var card = ClubStanding(team: self)
        for game in games where game.includes(self) {
            card.record(scored: game.goals(self), allowed: game.goals(game.rival(self)))
        }
        return card
    }

    func versus(_ opponent: ClubTeam, games: [ClubGame]) -> [ClubGame] {
        games.filter { $0.includes(self) && $0.includes(opponent) }
    }

    func hotStreak(_ games: [ClubGame]) -> Int {
        let latest = games.reversed().filter { $0.includes(self) }
        return latest.prefix { $0.winner() == self }.count
    }

    func form(_ games: [ClubGame]) -> String {
        let recent = games.filter { $0.includes(self) }.suffix(5)
        if recent.isEmpty { return "No results" }
        return recent.map { $0.winner() == nil ? "D" : $0.winner() == self ? "W" : "L" }.joined(separator: " ")
    }
}

enum ClubSport: String, CaseIterable, Codable {
    case tennis = "Table tennis", bowls = "Deck bowls", hoops = "Hoops", toss = "Ring toss"

    func fit(_ player: ClubMember) -> Int {
        switch self {
        case .tennis: (player.touch * 3 + player.speed * 2) / 5
        case .bowls: (player.focus * 3 + player.touch) / 4
        case .hoops: (player.speed * 3 + player.focus + player.touch) / 5
        case .toss: (player.focus + player.touch) / 2
        }
    }

    func points(_ attack: Int, defense: Int) -> Int {
        let gap = max(0, attack - defense / 3)
        switch self {
        case .tennis: return min(21, gap / 4)
        case .bowls: return min(10, gap / 8)
        case .hoops: return min(40, 2 * (gap / 5))
        case .toss: return min(15, gap / 6)
        }
    }

    func loss(_ weather: HarborAir, indoors: Bool) -> Int {
        guard !indoors else { return 0 }
        switch self {
        case .hoops: return max(0, weather.wind - 14)
        case .bowls: return weather.swell / 2
        case .tennis: return weather.wind
        case .toss: return weather.rain / 6
        }
    }

    func popularity(_ group: ClubAge) -> Int {
        switch (self, group) {
        case (.hoops, .junior), (.tennis, .adult), (.bowls, .senior): return 24
        case (.toss, _): return 12
        default: return 5
        }
    }

    func drillCost(_ minutes: Int, count: Int) -> Int {
        let rate = self == .hoops ? 4 : self == .tennis ? 3 : 2
        return (minutes * count * rate + 119) / 120
    }
}

struct ClubStanding: Identifiable {
    let team: ClubTeam
    var won = 0, lost = 0, tied = 0, made = 0, against = 0
    var id: ClubTeam { team }
    var points: Int { won * 3 + tied }
    var played: Int { won + lost + tied }
    var margin: Int { made - against }

    mutating func record(scored: Int, allowed: Int) {
        if scored == allowed { tied += 1 }
        else if scored > allowed { won += 1 }
        else { lost += 1 }
        made += scored
        against += allowed
    }

    func ahead(of other: Self) -> Bool {
        if points != other.points { return points > other.points }
        if margin != other.margin { return margin > other.margin }
        if made != other.made { return made > other.made }
        return team.rawValue < other.team.rawValue
    }

    func standingLine() -> String {
        "\(team.rawValue) · \(points) pts · \(won)W \(tied)D \(lost)L · \(made)–\(against)"
    }

    func path(to leader: Self, remaining: Int) -> String {
        if leader.team == team { return "Currently first" }
        let gap = leader.points - points
        if gap == 0 { return "Level on points" }
        if gap > remaining * 3 { return "Out of reach on this schedule" }
        return "\(gap) points back · minimum \((gap + 2) / 3) wins to catch up with wins alone"
    }
}

struct ClubPair: Codable, Equatable, Identifiable {
    let home, away: ClubTeam
    var id: String { home.rawValue + "-" + away.rawValue }

    static func fixtures(_ round: Int) -> [Self] {
        let sides = ClubTeam.allCases
        let cycle = sides.count - 1
        let index = round % cycle
        var rows: [Self] = []
        for pair in 0..<(sides.count / 2) {
            let lhs = pair == 0 ? sides[cycle] : sides[(index + pair) % cycle]
            let rhs = sides[(index - pair + cycle) % cycle]
            let swap = (round / cycle + pair).isMultiple(of: 2)
            rows.append(Self(home: swap ? lhs : rhs, away: swap ? rhs : lhs))
        }
        return rows
    }

    func banner() -> String {
        home.rawValue + " vs " + away.rawValue
    }

    func strengthGap(_ table: [ClubStanding]) -> Int {
        let first = table.first { $0.team == home }?.points ?? 0
        let second = table.first { $0.team == away }?.points ?? 0
        return abs(first - second)
    }
}

struct ClubGame: Codable, Equatable, Identifiable {
    let pair: ClubPair
    let day: Int
    let sport: ClubSport
    let left, right: Int
    let players: [Int]
    var id: String { String(day) + pair.id }

    func includes(_ side: ClubTeam) -> Bool {
        pair.home == side || pair.away == side
    }

    func goals(_ side: ClubTeam) -> Int {
        side == pair.home ? left : side == pair.away ? right : 0
    }

    func rival(_ side: ClubTeam) -> ClubTeam {
        pair.home == side ? pair.away : pair.home
    }

    func winner() -> ClubTeam? {
        left == right ? nil : left > right ? pair.home : pair.away
    }

    func scorecard() -> String {
        "\(pair.home.rawValue) \(left) – \(right) \(pair.away.rawValue)"
    }

    func verify(_ date: Int, fixture: ClubPair, game: ClubSport) throws {
        guard day == date, pair == fixture, sport == game, (0...40).contains(left), (0...40).contains(right),
              players.count == 6, Set(players).count == 6,
              players.prefix(3).allSatisfy(pair.home.roster().contains),
              players.suffix(3).allSatisfy(pair.away.roster().contains) else { throw WakeArchiveFault.invalid }
    }
}

enum ClubSelection: String, Codable, CaseIterable {
    case ready = "Best form", balanced = "Share starts", youth = "Junior focus"
}

struct ClubLeague: Codable, Equatable {
    var selection: ClubSelection = .balanced
    var captains: [ClubTeam: Int] = [:]
    var bench: Set<Int> = []
    var game: ClubSport = .tennis
    var play = true
    var showcase: ClubTeam?

    func check() throws {
        for side in ClubTeam.allCases {
            guard side.roster().filter({ bench.contains($0) }).count <= 2 else { throw WakeArchiveFault.invalid }
            if let leader = captains[side], !side.roster().contains(leader) || bench.contains(leader) {
                throw WakeArchiveFault.invalid
            }
        }
        guard bench.allSatisfy({ (0..<30).contains($0) }) else { throw WakeArchiveFault.invalid }
    }

    mutating func captain(_ member: Int?, for team: ClubTeam) {
        if let member {
            guard team.roster().contains(member) else { return }
            bench.remove(member)
        }
        captains[team] = member
    }

    func canBench(_ member: Int) -> Bool {
        guard let side = ClubTeam.allCases.first(where: { $0.roster().contains(member) }) else { return false }
        return !bench.contains(member) && side.roster().filter { !bench.contains($0) }.count > 3
    }

    mutating func rest(_ id: Int, enabled: Bool) {
        if enabled && canBench(id) {
            bench.insert(id)
            captains = captains.filter { $0.value != id }
        } else if !enabled { bench.remove(id) }
    }

    func priority(_ player: ClubMember) -> Int {
        let form = player.fitness(game)
        switch selection {
        case .ready: return form
        case .balanced: return form - player.starts * 11
        case .youth: return form + (player.age == .junior ? 24 : 0)
        }
    }

    func lineup(_ side: ClubTeam, members: [ClubMember]) -> [Int] {
        let eligible = side.roster().filter { !bench.contains($0) }
        let ordered = eligible.sorted { lhs, rhs in
            if captains[side] == lhs { return true }
            if captains[side] == rhs { return false }
            return priority(members[lhs]) > priority(members[rhs])
        }
        return Array(ordered.prefix(3))
    }

    func chemistry(_ group: [Int], members: [ClubMember]) -> Int {
        let ages = Set(group.map { members[$0].age })
        let combination = Set(group.map { members[$0].specialty })
        return ages.count * 2 + combination.count
    }

    func rating(_ group: [Int], members: [ClubMember], day: ClubConditions) -> Int {
        let base = group.reduce(0) { $0 + members[$1].fitness(game) } / max(1, group.count)
        let leader = group.first.map { members[$0].focus / 12 } ?? 0
        return base + chemistry(group, members: members) + leader - game.loss(day.air, indoors: day.inside)
    }

    func playGame(_ fixture: ClubPair, members: [ClubMember], day: ClubConditions, voyage: WakeVoyage) -> ClubGame {
        let home = lineup(fixture.home, members: members)
        let away = lineup(fixture.away, members: members)
        let a = rating(home, members: members, day: day)
        let b = rating(away, members: members, day: day)
        let factor = HotelSequence.sample(voyage, day: voyage.day, stream: 712 + (home.first ?? 0), count: 21) - 10
        let excitement = fixture.home == showcase || fixture.away == showcase ? 5 : 0
        return ClubGame(pair: fixture, day: voyage.day, sport: game,
                        left: game.points(a + factor + excitement, defense: b),
                        right: game.points(b - factor + excitement, defense: a), players: home + away)
    }

    func round(_ index: Int, members: [ClubMember], day: ClubConditions, voyage: WakeVoyage) -> [ClubGame] {
        guard play && day.leagueReady else { return [] }
        return ClubPair.fixtures(index).map { playGame($0, members: members, day: day, voyage: voyage) }
    }

    mutating func giveRespite(_ members: [ClubMember], threshold: Int) {
        bench.removeAll()
        for side in ClubTeam.allCases {
            let tired = side.roster().sorted { members[$0].fatigue > members[$1].fatigue }
            for index in tired.prefix(2) where members[index].fatigue >= threshold { rest(index, enabled: true) }
        }
    }
}
