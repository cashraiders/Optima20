import Foundation

enum DutyPeriod: String, CaseIterable, Codable, Identifiable {
    case dawn = "Morning", swing = "Afternoon", late = "Evening"
    var id: Self { self }
    var hours: String {
        switch self { case .dawn: "06–14"; case .swing: "14–22"; case .late: "22–06" }
    }
    func restHours(after previous: Self?) -> Int {
        guard let previous else { return 24 }
        func start(_ period: Self) -> Int {
            switch period { case .dawn: 6; case .swing: 14; case .late: 22 }
        }
        return max(0, 16 + start(self) - start(previous))
    }
}

enum CrewAim: String, CaseIterable, Codable {
    case skills = "Skills", recovery = "Recovery", fairness = "Fair shifts", coaching = "Coaching"
}

enum ServicePattern: String, CaseIterable, Codable {
    case port = "Early start", midday = "Lunch rush", evening = "Evening focus", even = "Equal shifts"

    func proportions(_ station: WakeDepartment) -> [Int] {
        switch self {
        case .even: return [1, 1, 1]
        case .port: return station == .entertainment ? [2, 4, 4] : [5, 3, 2]
        case .midday: return station == .pools || station == .dining ? [3, 6, 1] : [3, 4, 3]
        case .evening: return station == .entertainment || station == .dining ? [2, 3, 5] : [3, 4, 3]
        }
    }

    /// Integer apportionment avoids losing a scarce crew member to rounding.
    func split(_ count: Int, for station: WakeDepartment) -> [Int] {
        let weights = proportions(station)
        let total = weights.reduce(0,+)
        var seats = weights.map { count * $0 / total }
        let remainders = weights.map { count * $0 % total }
        let order = weights.indices.sorted { remainders[$0] > remainders[$1] }
        for index in order.prefix(count - seats.reduce(0,+)) { seats[index] += 1 }
        return seats
    }

    static func expected(_ voyage: WakeVoyage) -> Self {
        if voyage.day == 1 || voyage.day == voyage.days { return .port }
        if voyage.demandProfile == .seaDay { return .midday }
        return voyage.route == .aegean || voyage.route == .adriatic ? .evening : .even
    }
}

struct DutySlot: Hashable, Identifiable {
    let station: WakeDepartment
    let period: DutyPeriod
    let level: Int
    var id: String { station.rawValue + period.rawValue + String(level) }
    var lead: Bool { level == 0 }

    static func build(_ voyage: WakeVoyage, pattern: ServicePattern) -> [DutySlot] {
        WakeDepartment.allCases.flatMap { task in
            let count = voyage.allocation(for: task).crew
            let seats = pattern.split(count, for: task)
            return DutyPeriod.allCases.enumerated().flatMap { (offset, period) in
                (0..<seats[offset]).map { Self(station: task, period: period, level: $0) }
            }
        }
    }

    func intensity(on voyage: WakeVoyage) -> Int {
        let peak = ServicePattern.expected(voyage).proportions(station)
        let index = DutyPeriod.allCases.firstIndex(of: period) ?? 0
        let rush = peak[index] >= 5 ? 2 : 0
        let strain = voyage.carryover(for: station) > 0 ? 1 : 0
        return 2 + rush + strain + (period == .late ? 2 : 0)
    }

    func staffingGap(in voyage: WakeVoyage) -> Int {
        let standard = voyage.serviceTarget(for: station).crew
        let posted = voyage.allocation(for: station).crew
        return min(4, max(0, standard - posted))
    }
}

struct CrewMember: Identifiable, Codable, Equatable {
    let id: Int
    let specialty: WakeDepartment
    let preference: DutyPeriod
    var fatigue: Int
    var morale: Int
    var shifts = 0
    var nights = 0
    var streak = 0
    var previous: DutyPeriod?
    var skills: [WakeDepartment: Int]
    var lastTask: WakeDepartment?
    var trainingHours = 0

    static func hire(id: Int, seed: UInt64) -> Self {
        let distribution = [7, 7, 5, 5, 4]
        let trades = WakeDepartment.allCases
        let order = (id * 11 + Int(seed % 28)) % 28
        var offset = 0
        var specialty = WakeDepartment.crew
        for (index, count) in distribution.enumerated() {
            if order < offset + count { specialty = trades[index]; break }
            offset += count
        }
        let rank = order - offset
        let backup = trades[(trades.firstIndex(of: specialty)! + 1 + id % 3) % trades.count]
        let choice = DutyPeriod.allCases[(order + id / 5) % 3]
        let level = rank < 2 ? 5 : 3 + id % 2
        return Self(id: id, specialty: specialty, preference: choice, fatigue: (id * 7) % 5,
                    morale: 70 + (id * 13 + Int(seed % 11)) % 25, skills: [specialty: level, backup: 2])
    }

    func displayName() -> String {
        let names = ["Rina", "Luca", "Inez", "Leon", "Mae", "Ravi", "Sofia", "Yuri", "Faye", "Tomás",
                     "Noor", "Asha", "Marta", "Kai", "Eli", "Alex", "Mila", "Otto", "Jo", "Adrián",
                     "Min", "Vera", "Bo", "Hana", "Remy", "Olivia", "Nils", "Sara"]
        return "\(names[id]) · \(String(format: "%02d", id + 1))"
    }

    func validate(in voyage: WakeVoyage, watches: Int) throws {
        guard (0..<28).contains(id), (0...20).contains(fatigue), (0...100).contains(morale),
              (0...watches).contains(shifts), (0...shifts).contains(nights), (0...shifts).contains(streak),
              (0...watches * 4).contains(trainingHours), (previous == nil) == (streak == 0),
              (previous == nil) == (lastTask == nil), skills.values.allSatisfy({ (1...5).contains($0) })
        else { throw WakeArchiveFault.invalid }
        let original = Self.hire(id: id, seed: voyage.replaySeed)
        guard specialty == original.specialty, preference == original.preference,
              original.skills.allSatisfy({ skills[$0.key, default: 0] >= $0.value }) else { throw WakeArchiveFault.invalid }
    }

    func proficiency(_ task: WakeDepartment) -> Int { skills[task] ?? 0 }

    func eligibleToLead(_ task: WakeDepartment) -> Bool {
        proficiency(task) >= 4 && morale >= 45 && fatigue <= 14
    }

    func restDebt(for period: DutyPeriod) -> Int {
        let gap = max(0, 12 - period.restHours(after: previous))
        return gap / 2 + max(0, streak - 3) + fatigue / 5
    }

    func effort(_ slot: DutySlot, voyage: WakeVoyage) -> Int {
        let learning = max(0, 3 - proficiency(slot.station))
        let carry = restDebt(for: slot.period)
        return slot.intensity(on: voyage) + learning + carry + slot.staffingGap(in: voyage) / 2
    }

    func serviceQuality(_ slot: DutySlot, coached: Bool) -> Int {
        let ability = min(5, proficiency(slot.station) + (coached ? 1 : 0))
        let bonus = slot.period == preference ? 4 : 0
        let command = slot.lead && !eligibleToLead(slot.station) ? 10 : 0
        let score = 44 + 10 * ability + morale / 10 + bonus - command - fatigue * 2 - restDebt(for: slot.period)
        return max(0, min(100, score))
    }

    mutating func completeShift(_ slot: DutySlot, voyage: WakeVoyage, coached: Bool, breakMinutes: Int) {
        let load = effort(slot, voyage: voyage)
        let offDuty = slot.period.restHours(after: previous)
        let extraRest = breakMinutes / 15
        fatigue = min(20, max(0, fatigue + load - min(6, offDuty / 4) - extraRest))
        let recognition = (slot.period == preference ? 2 : -1) + (coached ? 2 : 0)
        morale = min(100, max(0, morale + recognition + extraRest - fatigue / 4 - max(0, streak - 4)))
        if coached && proficiency(slot.station) < 3 { skills[slot.station, default: 0] += 1 }
        if slot.period == .late { nights += 1 }
        shifts += 1
        streak += 1
        previous = slot.period
        lastTask = slot.station
    }

    mutating func standDown(training: WakeDepartment?) {
        fatigue = max(0, fatigue - (training == nil ? 9 : 5))
        morale = min(100, morale + (training == nil ? 5 : 3))
        streak = 0
        previous = nil
        lastTask = nil
        if let training, proficiency(training) < 5 {
            trainingHours += 4
            skills[training, default: 0] += 1
        }
    }

    func suitability(_ slot: DutySlot, aim: CrewAim, desired: DutyRequest?) -> Int {
        var value = 5 * proficiency(slot.station) + morale / 10 - fatigue
        if slot.lead { value += eligibleToLead(slot.station) ? 26 : -15 }
        if slot.period == preference { value += 4 }
        if slot.period.restHours(after: previous) < 8 { value -= 50 }
        switch aim {
        case .skills: value += proficiency(slot.station) * 10
        case .recovery: value -= restDebt(for: slot.period) * 6 + fatigue * 3
        case .fairness: value -= shifts * 5 + (slot.period == .late ? nights * 9 : 0)
        case .coaching:
            if !slot.lead && proficiency(slot.station) == 2 { value += 24 }
            else if slot.lead && eligibleToLead(slot.station) { value += 15 }
        }
        if let desired {
            if desired.rest { value -= 550 }
            if slot.station == desired.trade { value += 180 }
            if slot.period == desired.period { value += 140 }
        }
        return value
    }
}

struct DutyRequest: Codable, Equatable {
    var rest = false
    var trade: WakeDepartment?
    var period: DutyPeriod?
    var course: WakeDepartment?

    func matches(_ slot: DutySlot?) -> Bool {
        if rest { return slot == nil }
        guard let slot else { return trade == nil && period == nil }
        return (trade == nil || trade == slot.station) && (period == nil || period == slot.period)
    }

    func check() throws {
        guard !(rest && (trade != nil || period != nil)), course == nil || rest else { throw WakeArchiveFault.invalid }
    }
}
