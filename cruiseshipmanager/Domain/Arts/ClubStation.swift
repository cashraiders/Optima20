import Foundation

enum ClubPrize: String, CaseIterable {
    case victory = "Most wins", effort = "Dedication", allRound = "All-round ability", fresh = "Fresh legs"
}

struct ClubRecord: Equatable, Codable, Identifiable {
    let day: Int
    let game: ClubSport
    let matches: [ClubGame]
    let clinics: [Int]
    let indoors: Bool
    let turnout, fans, rating, cost, mood: Int
    var id: Int { day }

    func verify(_ expected: Int, round: Int) throws {
        guard day == expected, matches.isEmpty || matches.count == 3,
              clinics.count <= 30, Set(clinics).count == clinics.count, clinics.allSatisfy({ (0..<30).contains($0) }),
              (0...100).contains(turnout), (0...turnout).contains(fans), (0...100).contains(rating),
              (0...180).contains(cost), (-4...2).contains(mood), !matches.isEmpty || turnout == 0 else {
            throw WakeArchiveFault.invalid
        }
        let fixtures = ClubPair.fixtures(round)
        for (index, match) in matches.enumerated() {
            try match.verify(day, fixture: fixtures[index], game: game)
        }
    }

    func headline() -> String {
        let line = matches.isEmpty ? "No league play" : "\(game.rawValue) · \(matches.count) fixtures · \(fans) fans"
        return "\(line) · \(clinics.count) trained · \(rating)/100."
    }

    func bulletin() -> String {
        let top = "Day \(day) · \(headline())"
        return ([top] + matches.map { $0.scorecard() }).joined(separator: "\n")
    }

    func closeGames(_ spread: Int) -> [ClubGame] {
        matches.filter { abs($0.left - $0.right) <= spread }
    }
}

struct ClubDay {
    let day: ClubConditions
    let sessions: [ClubSession]
    let games: [ClubGame]
    let demand, audience: Int
    let members: [ClubMember]
    let expenses: [(String, Int)]
    let rating, mood: Int

    func record(_ voyage: WakeVoyage, league: ClubLeague) -> ClubRecord {
        ClubRecord(day: voyage.day, game: league.game, matches: games, clinics: sessions.flatMap(\.attended),
                   indoors: day.inside, turnout: demand, fans: audience, rating: rating,
                   cost: min(180, expenses.reduce(0) { $0 + $1.1 }), mood: mood)
    }

    func reached() -> Set<Int> {
        Set(sessions.flatMap(\.attended)).union(games.flatMap(\.players))
    }

    func risks(_ threshold: Int) -> [ClubMember] {
        members.filter { $0.fatigue >= threshold }.sorted { $0.fatigue > $1.fatigue }
    }

    func doubleDuty() -> [Int] {
        let competitors = Set(games.flatMap(\.players))
        return sessions.flatMap(\.attended).filter(competitors.contains)
    }

    func byAge(_ group: ClubAge) -> Int {
        reached().filter { members[$0].age == group }.count
    }
}

struct ClubStation: StationProgram {
    let entered: Int
    var players: [ClubMember]
    var kit = ClubKit()
    var plan = ClubPlan()
    var league = ClubLeague()
    var academy = ClubAcademy()
    var log: [ClubRecord] = []
    var card: [Int: ClubSport] = [:]
    var rounds: Int { log.filter { !$0.matches.isEmpty }.count }

    static func initial(_ voyage: WakeVoyage) -> Self {
        var station = Self(entered: voyage.day, players: ClubMember.board(voyage))
        if voyage.route == .nordic { station.league.game = .bowls }
        return station
    }

    func validate(for voyage: WakeVoyage) throws {
        guard (3...14).contains(voyage.days), (1...voyage.days).contains(voyage.day),
              (1...voyage.day).contains(entered), players.count == 30,
              log.count == voyage.day - entered + (voyage.isComplete ? 1 : 0),
              card.keys.allSatisfy({ $0 > voyage.day && $0 <= voyage.days }) else { throw WakeArchiveFault.invalid }
        try league.check()
        try academy.check()
        try kit.check()
        try plan.check()
        var completed = 0
        for (index, report) in log.enumerated() {
            try report.verify(entered + index, round: completed)
            if !report.matches.isEmpty { completed += 1 }
        }
        try reconcilePlayers()
    }

    private func reconcilePlayers() throws {
        var starts = [Int: Int](), wins = [Int: Int](), clinics = [Int: Int]()
        for record in log {
            for id in record.clinics { clinics[id, default: 0] += 1 }
            for game in record.matches {
                let won = game.winner()?.roster() ?? []
                for id in game.players {
                    starts[id, default: 0] += 1
                    if won.contains(id) { wins[id, default: 0] += 1 }
                }
            }
        }
        for (index, member) in players.enumerated() {
            try member.verify(index, watches: log.count)
            guard member.starts == starts[index, default: 0], member.wins == wins[index, default: 0],
                  member.sessions == clinics[index, default: 0] else { throw WakeArchiveFault.invalid }
        }
    }

    func trained(_ sessions: [ClubSession]) -> [ClubMember] {
        var next = players
        for clinic in sessions {
            for id in clinic.attended {
                next[id].train(clinic.lesson, coaching: clinic.coaching)
            }
        }
        return next
    }

    func cooldown(_ trained: [ClubMember], clinics: [ClubSession], matches: [ClubGame]) -> [ClubMember] {
        var next = trained
        for index in next.indices {
            let load = clinics.first { $0.attended.contains(index) }?.lesson.minutes ?? 0
            let game = matches.first { $0.players.contains(index) }
            next[index].recover(training: load, game: game, rest: 13 + plan.coolDown / 3)
        }
        return next
    }

    func lineItems(_ day: ClubConditions, clinics: [ClubSession], played: Bool) -> [(String, Int)] {
        let classes = clinics.reduce(0) { $0 + $1.lesson.sport.drillCost($1.lesson.minutes, count: $1.attended.count) }
        let outfit = ClubSport.allCases.reduce(0) { $0 + kit.price($1, port: day.port) }
        let wages = academy.coachLoads(day).values.reduce(0) { $0 + $1 / 8 }
        return [("Venue & staff", plan.cost(day, match: played)), ("Instruction", classes + wages), ("Equipment", outfit)]
    }

    func review(_ clinics: [ClubSession], games: [ClubGame], seen: Int, demand: Int) -> Int {
        guard !games.isEmpty || !clinics.isEmpty else { return 0 }
        let sum = clinics.reduce(0) { $0 + $1.satisfaction(players) }
        let leagueScore = games.isEmpty ? 0 : 55 + seen * 45 / max(1, demand)
        let count = clinics.count + (league.play ? 1 : 0)
        let missing = clinics.reduce(0) { $0 + $1.misses(academy.invitations).count }
        return max(0, (sum + leagueScore) / max(1, count) - 3 * missing)
    }

    func goodwill(_ rating: Int, competitors: [ClubMember]) -> Int {
        if !academy.lessons.contains(where: \.open) && !league.play { return 0 }
        let strain = competitors.filter { $0.fatigue >= 78 }.count
        let reception = rating >= 88 ? 2 : rating >= 76 ? 1 : rating >= 60 ? 0 : rating >= 40 ? -1 : -3
        return max(-4, reception - strain / 4)
    }

    func simulate(_ voyage: WakeVoyage) -> ClubDay {
        let day = ClubConditions(station: self, voyage: voyage)
        let clinics = academy.sessions(day, players: players)
        let next = trained(clinics)
        let games = league.round(rounds, members: next, day: day, voyage: voyage)
        let final = cooldown(next, clinics: clinics, matches: games)
        let demand = games.isEmpty ? 0 : plan.attendance(voyage, day: day, game: league.game, feature: league.showcase != nil)
        let seen = plan.bleachers(day: day, interested: demand)
        let rating = review(clinics, games: games, seen: seen, demand: demand)
        return ClubDay(day: day, sessions: clinics, games: games, demand: demand, audience: seen, members: final,
                       expenses: lineItems(day, clinics: clinics, played: !games.isEmpty),
                       rating: rating, mood: goodwill(rating, competitors: final))
    }

    func outcome(for voyage: WakeVoyage) -> StationOutcome {
        let result = simulate(voyage).record(voyage, league: league)
        return .init(cost: result.cost, mood: result.mood, summary: result.headline())
    }

    mutating func close(_ voyage: WakeVoyage) {
        guard !voyage.isComplete, entered + log.count == voyage.day else { return }
        let result = simulate(voyage)
        log.append(result.record(voyage, league: league))
        players = result.members
        kit.settle(result.day, sessions: result.sessions, games: result.games)
        league.bench.removeAll()
        academy.advance(result.day)
        if let sport = card.removeValue(forKey: voyage.day + 1) { league.game = sport }
    }

    func medalists(_ prize: ClubPrize, age: ClubAge?) -> [ClubMember] {
        let entrants = players.filter { (age == nil || $0.age == age) && ($0.sessions > 0 || $0.starts > 0) }
        return entrants.sorted { a, b in
            if a.accolade(prize) == b.accolade(prize) { return a.id < b.id }
            return a.accolade(prize) > b.accolade(prize)
        }
    }

    func certificate(_ player: ClubMember, prize: ClubPrize, route: WakeRoute) -> String {
        let header = "Meridia Sports Club · " + route.title
        return "\(header)\n\(prize.rawValue) · \(player.badge())\n\(player.wins) wins in \(player.starts) starts · \(player.sessions) clinics"
    }
}
