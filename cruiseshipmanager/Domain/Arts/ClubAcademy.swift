import Foundation

enum ClubAge: String, CaseIterable, Codable {
    case junior = "Juniors", adult = "Adults", senior = "Seniors"
}

enum ClubSkill: String, CaseIterable, Codable {
    case foundation = "First steps", rally = "Improvers", elite = "Advanced"

    func alignment(_ ability: Int) -> Int {
        let target = self == .foundation ? 43 : self == .rally ? 64 : 82
        return max(0, 30 - abs(ability - target))
    }
}

struct ClubMember: Codable, Equatable, Identifiable {
    let id: Int
    let age: ClubAge
    let specialty: ClubSport
    var speed, touch, focus, fatigue: Int
    var starts = 0, sessions = 0, wins = 0

    static func board(_ voyage: WakeVoyage) -> [Self] {
        (0..<30).map { id in
            let age = ClubAge.allCases[id % 3]
            let draw = HotelSequence.sample(voyage, day: 0, stream: 780 + id, count: 10000)
            let sport = ClubSport.allCases[draw % 4]
            return Self(id: id, age: age, specialty: sport, speed: 37 + (draw / 4) % 46,
                        touch: 43 + (draw / 32) % 39, focus: 41 + (draw / 13) % 45, fatigue: draw % 24)
        }
    }

    func verify(_ index: Int, watches: Int) throws {
        guard id == index, age == ClubAge.allCases[index % 3], (0...100).contains(fatigue),
              (0...100).contains(speed), (0...100).contains(touch), (0...100).contains(focus),
              (0...watches).contains(starts), (0...watches).contains(sessions),
              (0...starts).contains(wins) else { throw WakeArchiveFault.invalid }
    }

    func badge() -> String {
        let names = ["Rae", "Yu", "Ines", "Bo", "Cam", "Elif", "Ash", "Vic", "Lou", "Finn"]
        let suffix = ["N", "K", "P"][id / 10]
        return "\(names[id % 10]) \(suffix)."
    }

    func fitness(_ sport: ClubSport) -> Int {
        max(0, sport.fit(self) + (sport == specialty ? 8 : 0) - fatigue / 3)
    }

    func interest(_ lesson: ClubLesson) -> Int {
        let fit = lesson.level.alignment(lesson.sport.fit(self))
        let draw = lesson.sport.popularity(age) + (specialty == lesson.sport ? 18 : 0)
        return fit + draw - fatigue / 4 + (lesson.group == age ? 20 : 0)
    }

    mutating func train(_ lesson: ClubLesson, coaching: Int) {
        let ability = lesson.sport.fit(self)
        let challenge = lesson.level.alignment(ability)
        let gain = min(7, 1 + (challenge + coaching) * lesson.minutes / 1400)
        switch lesson.sport {
        case .tennis: touch = min(100, touch + gain)
        case .hoops: speed = min(100, speed + gain)
        case .bowls: focus = min(100, focus + gain)
        case .toss:
            focus = min(100, focus + (gain + 1) / 2)
            touch = min(100, touch + gain / 2)
        }
        sessions += 1
    }

    mutating func recover(training: Int, game: ClubGame?, rest: Int) {
        let load = training / 3 + (game == nil ? 0 : 24)
        if let game {
            starts += 1
            if game.winner()?.roster().contains(id) == true { wins += 1 }
        }
        fatigue = min(100, max(0, fatigue + load - rest - (load == 0 ? 15 : 0)))
    }

    func accolade(_ title: ClubPrize) -> Int {
        switch title {
        case .victory: return wins * 12 + starts
        case .effort: return sessions * 10 + starts
        case .allRound: return speed + touch + focus
        case .fresh: return (100 - fatigue) + sessions + starts
        }
    }
}

enum ClubCoach: String, Codable, CaseIterable {
    case alex = "Alex", remy = "Remy", sol = "Sol"

    func fit(_ lesson: ClubLesson) -> Int {
        let technical: Int
        switch (self, lesson.sport) {
        case (.alex, .hoops), (.remy, .bowls), (.sol, .toss), (.sol, .tennis): technical = 19
        default: technical = 11
        }
        let preferred: ClubSkill = self == .alex ? .elite : self == .remy ? .rally : .foundation
        return technical + (lesson.level == preferred ? 11 : 0)
    }

    func recovery(_ minutes: Int, starting: Int) -> Int {
        max(0, min(100, starting + minutes / 2 - (minutes == 0 ? 46 : 24)))
    }
}

struct ClubLesson: Codable, Equatable, Identifiable {
    let id: Int
    var sport: ClubSport
    var level: ClubSkill
    var coach: ClubCoach
    var group: ClubAge?
    var minutes = 45
    var open = true

    func verify(_ expected: Int) throws {
        guard id == expected, (30...90).contains(minutes), minutes.isMultiple(of: 15) else { throw WakeArchiveFault.invalid }
    }

    func title() -> String {
        String(format: "%02d:00", 9 + id * 3) + " · " + sport.rawValue
    }

    func available(_ player: ClubMember) -> Bool {
        guard open, group == nil || player.age == group else { return false }
        return player.fatigue < 90 && player.interest(self) > 5
    }

    func capacity(_ day: ClubConditions, skill: Int) -> Int {
        guard day.usable, open else { return 0 }
        let reach = group == .junior ? 6 : 8
        let capacity = reach + skill / 8 + day.poolHands / 2
        return max(0, min(day.inside ? 9 : 13, capacity, day.equipment[sport, default: 0]))
    }

    func coachMinutes(_ day: ClubConditions) -> Int {
        guard open && day.usable else { return 0 }
        return minutes + (group == .junior ? 15 : 0)
    }

    func conflicts(_ stage: StageProgram) -> Bool {
        let start = (9 + id * 3) * 60
        return open && stage.starts().contains { start < stage.end($0) && start + minutes > $0 }
    }
}

enum ClubPriority: String, CaseIterable, Codable {
    case spread = "Fewest sessions", desire = "Most interested", newcomers = "New learners"
}

struct ClubAcademy: Codable, Equatable {
    var lessons = [
        ClubLesson(id: 0, sport: .bowls, level: .rally, coach: .remy),
        ClubLesson(id: 1, sport: .hoops, level: .elite, coach: .alex),
        ClubLesson(id: 2, sport: .toss, level: .foundation, coach: .sol)
    ]
    var invitations: [Int: Int] = [:]
    var fatigue: [ClubCoach: Int] = [:]
    var priority: ClubPriority = .spread

    func check() throws {
        guard lessons.count == 3, fatigue.values.allSatisfy({ (0...100).contains($0) }),
              invitations.allSatisfy({ (0..<30).contains($0.key) && lessons.indices.contains($0.value) })
        else { throw WakeArchiveFault.invalid }
        for (index, lesson) in lessons.enumerated() { try lesson.verify(index) }
    }

    func coaching(_ coach: ClubCoach, for lesson: ClubLesson, used: Int) -> Int {
        max(0, coach.fit(lesson) - fatigue[coach, default: 0] / 6 - used / 12)
    }

    func coachLoads(_ day: ClubConditions) -> [ClubCoach: Int] {
        var loads = [ClubCoach: Int]()
        for lesson in lessons { loads[lesson.coach, default: 0] += lesson.coachMinutes(day) }
        return loads
    }

    mutating func assignCoaches(_ day: ClubConditions) {
        var minutes: [ClubCoach: Int] = [:]
        for lesson in lessons.sorted(by: { $0.minutes > $1.minutes }) where lesson.open {
            let best = ClubCoach.allCases.max {
                coaching($0, for: lesson, used: minutes[$0, default: 0]) < coaching($1, for: lesson, used: minutes[$1, default: 0])
            }
            if let best {
                lessons[lesson.id].coach = best
                minutes[best, default: 0] += lesson.coachMinutes(day)
            }
        }
    }

    func rank(_ member: ClubMember, lesson: ClubLesson) -> Int {
        let fit = member.interest(lesson)
        switch priority {
        case .spread: return fit - member.sessions * 20
        case .desire: return fit
        case .newcomers: return fit + 100 - lesson.sport.fit(member)
        }
    }

    func candidates(_ lesson: ClubLesson, members: [ClubMember], taken: Set<Int>) -> [ClubMember] {
        members.filter { member in
            if taken.contains(member.id) || !lesson.available(member) { return false }
            if let invite = invitations[member.id] { return invite == lesson.id }
            return true
        }.sorted { a, b in
            let first = invitations[a.id] != nil, second = invitations[b.id] != nil
            if first != second { return first }
            return rank(a, lesson: lesson) > rank(b, lesson: lesson)
        }
    }

    func sessions(_ day: ClubConditions, players: [ClubMember]) -> [ClubSession] {
        var used = Set<Int>(), hours = [ClubCoach: Int]()
        var results = [ClubSession]()
        for lesson in lessons where lesson.open {
            let before = hours[lesson.coach, default: 0]
            let coaching = coaching(lesson.coach, for: lesson, used: before)
            let cap = max(0, lesson.capacity(day, skill: coaching) - day.awayPenalty(lesson))
            let queue = candidates(lesson, members: players, taken: used)
            let attended = Array(queue.prefix(cap).map(\.id))
            results.append(ClubSession(lesson: lesson, attended: attended, turned: Array(queue.dropFirst(cap).map(\.id)),
                                       coaching: coaching, limit: cap))
            used.formUnion(attended)
            hours[lesson.coach, default: 0] += lesson.coachMinutes(day)
        }
        return results
    }

    mutating func advance(_ day: ClubConditions) {
        let worked = coachLoads(day)
        for coach in ClubCoach.allCases {
            fatigue[coach] = coach.recovery(worked[coach, default: 0], starting: fatigue[coach, default: 0])
        }
        invitations.removeAll()
    }

    mutating func invite(_ id: Int, to lesson: ClubLesson?, members: [ClubMember]) {
        guard members.indices.contains(id) else { return }
        if let lesson, !lesson.available(members[id]) { return }
        invitations[id] = lesson?.id
    }
}

struct ClubSession: Identifiable {
    let lesson: ClubLesson
    let attended, turned: [Int]
    let coaching, limit: Int
    var id: Int { lesson.id }

    func satisfaction(_ players: [ClubMember]) -> Int {
        guard !attended.isEmpty else { return 0 }
        let sum = attended.reduce(0) { $0 + players[$1].interest(lesson) }
        return min(100, 25 + coaching + sum / attended.count)
    }

    func misses(_ invitations: [Int: Int]) -> [Int] {
        invitations.filter { $0.value == id && !attended.contains($0.key) }.keys.sorted()
    }

    func gain(_ player: ClubMember) -> Int {
        guard attended.contains(player.id) else { return 0 }
        var copy = player
        copy.train(lesson, coaching: coaching)
        return lesson.sport.fit(copy) - lesson.sport.fit(player)
    }
}
