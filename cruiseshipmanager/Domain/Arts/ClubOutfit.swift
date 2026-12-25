import Foundation

enum ClubGround: String, CaseIterable, Codable {
    case deck = "Open court", indoor = "Indoor studio", move = "Move indoors if needed"
}

struct ClubPlan: Codable, Equatable {
    var ground: ClubGround = .move
    var extraCrew = false
    var earlyGame = false
    var coolDown = 15
    var spectatorRows = 2
    var canopy = false
    var broadcast = false

    func check() throws {
        guard (0...45).contains(coolDown), coolDown.isMultiple(of: 15),
              (0...5).contains(spectatorRows) else { throw WakeArchiveFault.invalid }
    }

    func clashes(start: Int, end: Int) -> Bool {
        let whistle = earlyGame ? 1020 : 1140
        return start < whistle + 90 && end > whistle
    }

    func permit(_ air: HarborAir) -> Bool {
        let rain = canopy ? 65 : 35
        return air.wind < 23 && air.warmth >= 12 && air.rain < rain && air.swell < 21
    }

    func inside(_ air: HarborAir) -> Bool {
        ground == .indoor || (ground == .move && !permit(air))
    }

    func attendance(_ voyage: WakeVoyage, day: ClubConditions, game: ClubSport, feature: Bool) -> Int {
        let base = 8 + voyage.mood / 7 + (feature ? 10 : 0)
        let indoors = day.inside ? 9 : day.air.walkComfort(shaded: canopy) / 8
        let conflict = day.stage?.starts().contains {
            clashes(start: $0, end: day.stage?.end($0) ?? $0)
        } == true
        let competition = conflict ? 12 : 0
        let local = game == .bowls && voyage.route == .nordic ? 7 : 0
        return max(0, base + indoors + local - competition)
    }

    func bleachers(day: ClubConditions, interested: Int) -> Int {
        let seats = spectatorRows * (day.inside ? 4 : 7)
        let extra = broadcast ? 18 : 0
        return min(interested, seats + extra)
    }

    func cost(_ day: ClubConditions, match: Bool) -> Int {
        let rental = (day.inside ? 12 : 0) + (canopy ? 6 : 0)
        let wages = (extraCrew ? 14 : 0) + coolDown / 3
        return rental + wages + (match ? 8 + spectatorRows * 2 + (broadcast ? 10 : 0) : 0)
    }
}

struct ClubKit: Equatable, Codable {
    var stock = [ClubSport: Int]()
    var buy = [ClubSport: Int]()
    var repair: ClubSport?
    var damage = [ClubSport: Int]()

    func check() throws {
        for sport in ClubSport.allCases {
            let sound = stock[sport, default: 10], worn = damage[sport, default: 0]
            guard (0...18).contains(sound), (0...18).contains(worn), sound + worn <= 18,
                  (0...8).contains(buy[sport, default: 0]) else { throw WakeArchiveFault.invalid }
        }
    }

    func receive(_ sport: ClubSport, port: Bool) -> Int {
        guard port else { return 0 }
        let stored = stock[sport, default: 10] + damage[sport, default: 0]
        return min(18 - stored, buy[sport, default: 0])
    }

    func mend(_ sport: ClubSport) -> Int {
        guard repair == sport else { return 0 }
        return min(4, damage[sport, default: 0])
    }

    func ready(_ port: Bool) -> [ClubSport: Int] {
        var count: [ClubSport: Int] = [:]
        for sport in ClubSport.allCases {
            count[sport] = stock[sport, default: 10] + receive(sport, port: port) + mend(sport)
        }
        return count
    }

    func price(_ sport: ClubSport, port: Bool) -> Int {
        let rate = sport == .hoops ? 4 : sport == .tennis ? 3 : 2
        return receive(sport, port: port) * rate + mend(sport)
    }

    func drain(_ sport: ClubSport, sessions: [ClubSession], games: [ClubGame]) -> Int {
        let loads = sessions.filter { $0.lesson.sport == sport }
        let minutes = loads.reduce(0) { $0 + $1.lesson.minutes * $1.attended.count }
        return minutes / 310 + (games.first?.sport == sport ? 1 : 0)
    }

    mutating func settle(_ day: ClubConditions, sessions: [ClubSession], games: [ClubGame]) {
        for sport in ClubSport.allCases {
            let start = day.equipment[sport, default: 0]
            let loss = min(start, drain(sport, sessions: sessions, games: games))
            stock[sport] = start - loss
            damage[sport] = damage[sport, default: 0] + loss - mend(sport)
        }
        if day.port { buy.removeAll() }
        repair = nil
    }

    mutating func prepare(_ league: ClubLeague, lessons: [ClubLesson]) {
        let demand = ClubSport.allCases.map { sport in
            let count = lessons.filter { $0.open && $0.sport == sport }.count
            return (sport, min(18, (league.play && league.game == sport ? 8 : 0) + count * 10))
        }
        let missing = demand.map { ($0.0, $0.1 - stock[$0.0, default: 10]) }.filter { $0.1 > 0 }
        repair = missing.filter { damage[$0.0, default: 0] > 0 }.max { $0.1 < $1.1 }?.0
        buy.removeAll()
        for (sport, gap) in missing {
            let space = 18 - stock[sport, default: 10] - damage[sport, default: 0]
            buy[sport] = max(0, min(8, gap - mend(sport), space))
        }
    }
}

struct ClubConditions {
    let air: HarborAir
    let inside, usable, port, leagueReady: Bool
    let poolHands: Int
    let equipment: [ClubSport: Int]
    let stage: StageProgram?
    let visits: Bool

    init(station: ClubStation, voyage: WakeVoyage, compareStage: Bool = true) {
        air = HarborAir.sample(voyage, day: voyage.day)
        inside = station.plan.inside(air)
        port = voyage.isPortCall(day: voyage.day)
        equipment = station.kit.ready(port)
        poolHands = voyage.allocation(for: .pools).crew + (station.plan.extraCrew ? 1 : 0)
        usable = poolHands > 0 && (inside || station.plan.permit(air))
        leagueReady = usable && poolHands >= 2 && equipment[station.league.game, default: 0] >= 6
        stage = compareStage ? voyage.stage?.confirmedBill(voyage) : nil
        visits = port && voyage.shore != nil
    }

    func awayPenalty(_ lesson: ClubLesson) -> Int {
        let portLoss = visits && lesson.id < 2 ? 3 : 0
        if let stage, lesson.conflicts(stage) { return portLoss + 2 }
        return portLoss
    }

    func findings(_ league: ClubLeague) -> [String] {
        var items: [String] = []
        if poolHands == 0 { items.append("Assign pool crew or hire relief.") }
        if !inside && !usable && poolHands > 0 { items.append("Weather hold. Switch to the studio.") }
        if league.play && poolHands == 1 { items.append("Matches require two pool staff.") }
        if league.play && equipment[league.game, default: 0] < 6 { items.append("Restore six kits for the league.") }
        if visits { items.append("Port tours reduce morning and noon turnout.") }
        return items
    }
}
