import Foundation

struct RotationDay: Codable, Equatable, Identifiable {
    let day: Int
    let quality: Int
    let cost: Int
    let fatigue: Int
    let morale: Int
    let relief: Int
    let declined: Int
    let skills: Int
    var id: Int { day }

    func outcome() -> StationOutcome {
        let sentiment = (quality + morale / 5 - fatigue - min(8, declined)) / 15 - 5
        let mood = min(2, max(-4, sentiment))
        return StationOutcome(cost: cost, mood: mood,
                              summary: "Service \(quality)/100, \(relief) need relief, \(skills) skill points gained. Crew morale \(morale)%.")
    }

    func validate(day expected: Int) throws {
        guard day == expected, (0...100).contains(quality), (0...180).contains(cost), (0...20).contains(fatigue),
              (0...100).contains(morale), [relief, declined, skills].allSatisfy({ (0...28).contains($0) })
        else { throw WakeArchiveFault.invalid }
    }
}

struct RosterStation: StationProgram {
    var crew: [CrewMember]
    var requests: [Int: DutyRequest] = [:]
    var pattern: ServicePattern
    var aim: CrewAim = .skills
    var subject: WakeDepartment = .cabins
    var classSeats = 2
    var breakMinutes = 15
    var mentoring = true
    var log: [RotationDay] = []

    static func initial(_ voyage: WakeVoyage) -> Self {
        let members = (0..<voyage.crewCapacity).map { CrewMember.hire(id: $0, seed: voyage.replaySeed) }
        return Self(crew: members, pattern: .expected(voyage))
    }

    func validate(for voyage: WakeVoyage) throws {
        let closed = voyage.isComplete ? voyage.days : voyage.day - 1
        guard crew.map(\.id) == Array(0..<voyage.crewCapacity), requests.keys.allSatisfy(crew.indices.contains),
              log.count <= closed, (0...6).contains(classSeats), [0,15,30].contains(breakMinutes)
        else { throw WakeArchiveFault.invalid }
        try requests.values.forEach { try $0.check() }
        try crew.forEach { try $0.validate(in: voyage, watches: log.count) }
        for (index, record) in log.enumerated() {
            try record.validate(day: closed + index + 1 - log.count)
        }
    }

    func board(_ voyage: WakeVoyage) -> DutyBoard {
        DutyPlanning(voyage: voyage, station: self).calculate()
    }

    func outcome(for voyage: WakeVoyage) -> StationOutcome {
        board(voyage).closeout().outcome()
    }

    mutating func close(_ voyage: WakeVoyage) {
        let result = board(voyage)
        log.append(result.closeout())
        crew = result.lines.map(\.final)
        requests.removeAll()
    }

    mutating func request(_ preference: DutyRequest, for id: Int) {
        guard crew.indices.contains(id) else { return }
        var request = preference
        if request.rest { request.trade = nil; request.period = nil }
        else { request.course = nil }
        requests[id] = request == DutyRequest() ? nil : request
    }

    mutating func exchange(_ first: DutyLine, _ second: DutyLine) {
        guard first.id != second.id else { return }
        func transfer(_ task: DutySlot?, to id: Int) {
            let swap = DutyRequest(rest: task == nil, trade: task?.station, period: task?.period)
            request(swap, for: id)
        }
        transfer(first.slot, to: second.id)
        transfer(second.slot, to: first.id)
    }

    mutating func protectRest(_ voyage: WakeVoyage) -> Int {
        let free = max(0, voyage.crewCapacity - voyage.allocatedCrew)
        let claimed = requests.values.filter(\.rest).count
        let need = crew.filter { requests[$0.id] == nil && ($0.fatigue >= 10 || $0.streak >= 4) }
            .sorted { $0.fatigue * 2 + $0.streak > $1.fatigue * 2 + $1.streak }
        let choices = need.prefix(max(0, free - claimed))
        for person in choices { request(DutyRequest(rest: true), for: person.id) }
        return choices.count
    }

    func possibleSwaps(for line: DutyLine, board: DutyBoard) -> [DutyLine] {
        let candidates = board.lines.filter { other in
            other.id != line.id && (other.slot?.station != line.slot?.station || other.slot?.period != line.slot?.period)
        }
        return candidates.sorted { swapGain(line, $0) > swapGain(line, $1) }
    }

    func swapGain(_ first: DutyLine, _ second: DutyLine) -> Int {
        func quality(_ person: CrewMember, at slot: DutySlot?) -> Int {
            slot.map { person.serviceQuality($0, coached: false) } ?? 0
        }
        return quality(first.member, at: second.slot) + quality(second.member, at: first.slot)
             - quality(first.member, at: first.slot) - quality(second.member, at: second.slot)
    }

    func recommendCourse(_ voyage: WakeVoyage) -> WakeDepartment {
        let scores = WakeDepartment.allCases.map { task -> (WakeDepartment, Int) in
            let ready = crew.filter { $0.eligibleToLead(task) }.count
            let novice = crew.filter { $0.proficiency(task) == 3 }.count
            let vacancies = max(0, min(3, voyage.allocation(for: task).crew) - ready)
            let score = vacancies * 20 + novice + voyage.carryover(for: task) * 2 - ready
            return (task, score)
        }
        return scores.max { $0.1 < $1.1 }?.0 ?? .crew
    }

    mutating func offerTuition(_ voyage: WakeVoyage, task: WakeDepartment) -> Int {
        let openSeats = classSeats - requests.values.filter { $0.course != nil }.count
        let offDuty = voyage.crewCapacity - voyage.allocatedCrew - requests.values.filter(\.rest).count
        let places = max(0, min(openSeats, offDuty))
        let people = crew.filter { $0.fatigue <= 12 && $0.proficiency(task) < 5 && requests[$0.id] == nil }
            .sorted { a, b in
                let left = abs(a.proficiency(task) - 3), right = abs(b.proficiency(task) - 3)
                return left == right ? a.trainingHours < b.trainingHours : left < right
            }
        for person in people.prefix(places) { request(DutyRequest(rest: true, course: task), for: person.id) }
        return min(places, people.count)
    }

    func forecast(_ voyage: WakeVoyage) -> [RotationDay] {
        guard !voyage.isComplete else { return [] }
        var rehearsal = self, day = voyage
        var results: [RotationDay] = []
        while !day.isComplete {
            if Task.isCancelled { break }
            rehearsal.close(day)
            if let result = rehearsal.log.last { results.append(result) }
            day.recordServiceCarryover()
            day.isComplete = day.day == day.days
            if !day.isComplete { day.openNextWatch() }
        }
        return results
    }
}

struct RotationComparison: Identifiable {
    let aim: CrewAim
    let days: [RotationDay]
    var id: CrewAim { aim }

    static func evaluate(_ station: RosterStation, voyage: WakeVoyage) -> [Self] {
        CrewAim.allCases.compactMap { aim in
            guard !Task.isCancelled else { return nil }
            var variant = station
            variant.aim = aim
            return Self(aim: aim, days: variant.forecast(voyage))
        }
    }

    func average(_ key: KeyPath<RotationDay, Int>) -> Int {
        let total = days.reduce(0) { $0 + $1[keyPath: key] }
        return Int((Double(total) / Double(max(1, days.count))).rounded())
    }

    func periodSummary() -> String {
        let credits = days.reduce(0) { $0 + $1.skills }
        let charge = days.reduce(0) { $0 + $1.cost }
        let demand = days.reduce(0) { $0 + $1.relief }
        return "$\(charge) · \(credits) skill gains · \(demand) relief flags"
    }
}
