import Foundation

struct ClubSeason {
    let records: [ClubRecord]
    var games: [ClubGame] { records.flatMap(\.matches) }

    func table(through day: Int = 14) -> [ClubStanding] {
        let series = games.filter { $0.day <= day }
        let standings = ClubTeam.allCases.map { $0.report(series) }
        return standings.sorted { $0.ahead(of: $1) }
    }

    func climb(_ team: ClubTeam) -> [(Int, Int)] {
        records.filter { !$0.matches.isEmpty }.map { day in
            let ranking = table(through: day.day)
            return (day.day, 1 + (ranking.firstIndex { $0.team == team } ?? 0))
        }
    }

    func rivalry(_ team: ClubTeam, opponent: ClubTeam) -> ClubStanding {
        let matches = team.versus(opponent, games: games)
        return team.report(matches)
    }

    func pointsPerRound(_ team: ClubTeam) -> String {
        let row = team.report(games)
        guard row.played > 0 else { return "Unplayed" }
        return String(format: "%.2f per round", Double(row.points) / Double(row.played))
    }

    func comeback(_ team: ClubTeam) -> Int {
        let places = climb(team)
        guard let last = places.last?.1, let worst = places.map(\.1).max() else { return 0 }
        return worst - last
    }

    func matchDay(_ fixture: ClubPair) -> ClubGame? {
        games.last { $0.includes(fixture.home) && $0.includes(fixture.away) }
    }

    func podium() -> String {
        let lines = Array(table().prefix(3)).map { $0.standingLine() }
        return (["Meridia league · \(games.count) games"] + lines).joined(separator: "\n")
    }

    func totalQuote() -> Int {
        records.reduce(0) { $0 + $1.cost }
    }

    func engagement() -> Int {
        let athletes = Set(records.flatMap(\.clinics)).union(games.flatMap(\.players))
        return athletes.count
    }

    func watchList(_ sport: ClubSport?) -> [ClubRecord] {
        records.filter { sport == nil || ($0.game == sport && !$0.matches.isEmpty) }
            .sorted { $0.day > $1.day }
    }

    func highlights(_ spread: Int) -> [ClubGame] {
        records.flatMap { $0.closeGames(spread) }.sorted { abs($0.left - $0.right) < abs($1.left - $1.right) }
    }
}

enum ClubObjective: String, CaseIterable {
    case involvement = "Participation", economy = "Economy", ease = "Low fatigue", cheer = "Mood"
}

struct ClubTrial: Identifiable {
    let plan: ClubPlan
    let game: ClubSport
    let season: ClubSeason
    let fatigue: Int
    var id: String { plan.ground.rawValue + game.rawValue }

    func score(_ goal: ClubObjective) -> Int {
        let games = season.games.count
        let spend = season.totalQuote()
        switch goal {
        case .cheer: return season.records.reduce(0) { $0 + $1.mood } * 100 + games
        case .ease: return games - fatigue * 10
        case .involvement: return season.engagement() * 100 + games
        case .economy: return (games + season.records.reduce(0) { $0 + $1.clinics.count }) * 1000 / max(1, spend)
        }
    }

    func beats(_ other: Self, goal: ClubObjective) -> Bool {
        if score(goal) != other.score(goal) { return score(goal) > other.score(goal) }
        if season.totalQuote() != other.season.totalQuote() { return season.totalQuote() < other.season.totalQuote() }
        return id < other.id
    }

    func impact() -> String {
        let rounds = season.games.count / 3
        let mood = season.records.reduce(0) { $0 + $1.mood }
        return "\(rounds) rounds · \(season.engagement()) active · \(mood) mood · \(fatigue) peak closing fatigue"
    }
}

extension ClubStation {
    func forecast(_ voyage: WakeVoyage, days: Int) -> ClubTrial {
        var route = voyage
        var trial = self
        let until = min(voyage.days, voyage.day + days - 1)
        while !route.isComplete, route.day <= until {
            trial.close(route)
            if route.day == route.days { break }
            route.openNextWatch()
        }
        let season = ClubSeason(records: Array(trial.log.dropFirst(log.count)))
        return ClubTrial(plan: plan, game: league.game, season: season, fatigue: trial.players.map(\.fatigue).max() ?? 0)
    }

    func options(_ voyage: WakeVoyage, days: Int) -> [ClubTrial] {
        var trials = [ClubTrial]()
        for venue in ClubGround.allCases {
            for game in ClubSport.allCases {
                var choice = self
                choice.plan.ground = venue
                choice.league.game = game
                trials.append(choice.forecast(voyage, days: days))
            }
        }
        return trials
    }

    func marquee() -> ClubPair? {
        let sides = ClubSeason(records: log).table()
        let next = ClubPair.fixtures(rounds)
        return next.min { $0.strengthGap(sides) < $1.strengthGap(sides) }
    }

    mutating func setGame(_ sport: ClubSport?, on day: Int, voyage: WakeVoyage) {
        guard !voyage.isComplete, day >= voyage.day, day <= voyage.days else { return }
        if day == voyage.day {
            if let sport { league.game = sport }
        } else { card[day] = sport }
    }

    mutating func rotate(_ voyage: WakeVoyage) {
        guard voyage.day < voyage.days else { return }
        let sports = ClubSport.allCases
        let start = sports.firstIndex(of: league.game) ?? 0
        for day in (voyage.day + 1)...voyage.days {
            card[day] = sports[(start + day - voyage.day) % sports.count]
        }
    }

    func recent(_ id: Int) -> [ClubGame] {
        log.flatMap(\.matches).filter { $0.players.contains(id) }.reversed()
    }

    func bestClinic(_ id: Int) -> ClubLesson? {
        let player = players[id]
        return academy.lessons.filter { $0.available(player) }.max {
            player.interest($0) < player.interest($1)
        }
    }

    mutating func widenAccess(_ voyage: WakeVoyage) {
        academy.priority = .spread
        academy.invitations.removeAll()
        league.selection = .balanced
        let draft = simulate(voyage)
        let active = draft.reached()
        let waiting = players.filter { !active.contains($0.id) }.sorted { $0.sessions < $1.sessions }
        for player in waiting {
            if let clinic = bestClinic(player.id) {
                academy.invite(player.id, to: clinic, members: players)
            }
        }
    }
}
