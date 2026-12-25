import Foundation

/// Assign each service slot to one person. Hungarian augmenting paths find the maximum
/// total suitability, including preferences, without consuming a specialist twice.
/// The rectangular matrix has at most 28 rows and columns. Unused columns are relief staff.
enum DutyMatcher {
    static func fill(slots: [DutySlot], crew: [CrewMember], aim: CrewAim, requests: [Int: DutyRequest]) -> [Int: DutySlot] {
        guard !slots.isEmpty, slots.count <= crew.count else { return [:] }
        let costs = slots.map { slot in
            crew.map { person in -person.suitability(slot, aim: aim, desired: requests[person.id]) }
        }
        let result = minimize(costs)
        var filled: [Int: DutySlot] = [:]
        for (person, slot) in result.enumerated() where slot > 0 { filled[crew[person].id] = slots[slot - 1] }
        return filled
    }

    private static func minimize(_ costs: [[Int]]) -> [Int] {
        let n = costs.count, m = costs[0].count
        var staff = [Int](repeating: 0, count: m + 1)
        var u = [Int](repeating: 0, count: n + 1)
        var v = staff
        var previous = staff
        for row in 1...n {
            staff[0] = row
            var column = 0
            var slack = [Int](repeating: .max, count: m + 1)
            var seen = [Bool](repeating: false, count: m + 1)
            repeat {
                seen[column] = true
                let current = staff[column]
                var step = Int.max, target = 0
                for candidate in 1...m where !seen[candidate] {
                    let remainder = costs[current - 1][candidate - 1] - u[current] - v[candidate]
                    if remainder < slack[candidate] {
                        slack[candidate] = remainder
                        previous[candidate] = column
                    }
                    if slack[candidate] < step { step = slack[candidate]; target = candidate }
                }
                for index in 0...m {
                    if seen[index] { u[staff[index]] += step; v[index] -= step }
                    else { slack[index] -= step }
                }
                column = target
            } while staff[column] != 0
            repeat {
                let prior = previous[column]
                staff[column] = staff[prior]
                column = prior
            } while column != 0
        }
        return Array(staff.dropFirst())
    }
}

struct DutyLine: Identifiable {
    let member: CrewMember
    let final: CrewMember
    let slot: DutySlot?
    let coachedBy: Int?
    let course: WakeDepartment?
    let satisfaction: Int
    let declined: Bool
    var id: Int { member.id }

    func requiresRelief() -> Bool {
        guard let slot else { return false }
        return member.fatigue >= 14 || slot.period.restHours(after: member.previous) < 8 || final.fatigue >= 17
    }

    func dutyText() -> String {
        if let slot { return "\(slot.station.title) · \(slot.period.rawValue)" + (slot.lead ? " lead" : "") }
        if let course { return "Class · \(course.title)" }
        return "Off duty"
    }

    func flags() -> [String] {
        var warnings: [String] = []
        if declined { warnings.append("Preference missed") }
        if requiresRelief() { warnings.append("Needs relief") }
        if let slot, slot.lead, !member.eligibleToLead(slot.station) { warnings.append("Acting lead") }
        if let slot, member.proficiency(slot.station) < 2 { warnings.append("New task") }
        if final.morale < 40 { warnings.append("Low morale") }
        return warnings
    }
}

struct DutyPlanning {
    let voyage: WakeVoyage
    let station: RosterStation

    func calculate() -> DutyBoard {
        let slots = DutySlot.build(voyage, pattern: station.pattern)
        let assignments = DutyMatcher.fill(slots: slots, crew: station.crew, aim: station.aim, requests: station.requests)
        let guides = pairMentors(assignments)
        let courses = scheduleClasses(assignments)
        let lines = station.crew.map { member in
            prepareLine(member, slot: assignments[member.id], mentor: guides[member.id], course: courses[member.id])
        }
        return DutyBoard(day: voyage.day, lines: lines, peakMiss: serviceMismatch(), breakMinutes: station.breakMinutes)
    }

    /// One mentor coaches one novice during their own shift in the same service area.
    private func pairMentors(_ assignments: [Int: DutySlot]) -> [Int: Int] {
        guard station.mentoring else { return [:] }
        var mentors: [Int: Int] = [:]
        var used = Set<Int>()
        for person in station.crew {
            guard let task = assignments[person.id], !task.lead, person.proficiency(task.station) < 3 else { continue }
            let candidates = station.crew.filter { member in
                guard !used.contains(member.id), let post = assignments[member.id] else { return false }
                return post.period == task.period && post.station == task.station && member.eligibleToLead(task.station)
            }
            if let mentor = candidates.min(by: { $0.fatigue < $1.fatigue }) {
                used.insert(mentor.id)
                mentors[person.id] = mentor.id
            }
        }
        return mentors
    }

    private func scheduleClasses(_ assignments: [Int: DutySlot]) -> [Int: WakeDepartment] {
        guard station.classSeats > 0 else { return [:] }
        let idle = station.crew.filter { assignments[$0.id] == nil && $0.fatigue <= 12 }
        let ranked = idle.sorted { first, second in
            let a = station.requests[first.id]?.course != nil
            let b = station.requests[second.id]?.course != nil
            return a != b ? a : first.trainingHours < second.trainingHours
        }
        var classes: [Int: WakeDepartment] = [:]
        for person in ranked {
            let request = station.requests[person.id]
            if request?.rest == true && request?.course == nil { continue }
            let topic = request?.course ?? station.subject
            if person.proficiency(topic) < 5 { classes[person.id] = topic }
            if classes.count == station.classSeats { break }
        }
        return classes
    }

    private func prepareLine(_ member: CrewMember, slot: DutySlot?, mentor: Int?, course: WakeDepartment?) -> DutyLine {
        let request = station.requests[member.id]
        let accepted = (request?.matches(slot) ?? true) && (request?.course == nil || request?.course == course)
        var after = member
        if let slot {
            after.completeShift(slot, voyage: voyage, coached: mentor != nil, breakMinutes: station.breakMinutes)
        } else { after.standDown(training: course) }
        return DutyLine(member: member, final: after, slot: slot, coachedBy: mentor, course: course,
                        satisfaction: slot.map { member.serviceQuality($0, coached: mentor != nil) } ?? 0, declined: !accepted)
    }

    private func serviceMismatch() -> Int {
        let optimal = ServicePattern.expected(voyage)
        var missing = 0
        for task in WakeDepartment.allCases {
            let count = voyage.allocation(for: task).crew
            let need = optimal.split(count, for: task)
            let have = station.pattern.split(count, for: task)
            missing += zip(need, have).reduce(0) { $0 + max(0, $1.0 - $1.1) }
        }
        return missing
    }
}

struct DutyBoard {
    let day: Int
    let lines: [DutyLine]
    let peakMiss: Int
    let breakMinutes: Int

    func personnel(_ filter: DutyFilter, query: String, station: WakeDepartment?) -> [DutyLine] {
        let phrase = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return lines.filter { line in
            filter.includes(line)
            && (station == nil || station == line.slot?.station)
            && (phrase.isEmpty || line.member.displayName().localizedCaseInsensitiveContains(phrase)
                || line.dutyText().localizedCaseInsensitiveContains(phrase))
        }
    }

    func byShift(_ period: DutyPeriod, task: WakeDepartment) -> [DutyLine] {
        lines.filter { $0.slot?.period == period && $0.slot?.station == task }
            .sorted { ($0.slot?.level ?? 0) < ($1.slot?.level ?? 0) }
    }

    func trainingDelta(_ trade: WakeDepartment) -> Int {
        lines.reduce(0) { $0 + $1.final.proficiency(trade) - $1.member.proficiency(trade) }
    }

    func readyLeads(_ task: WakeDepartment) -> Int {
        lines.filter { $0.final.eligibleToLead(task) }.count
    }

    func exceptions() -> [DutyLine] {
        lines.filter { !$0.flags().isEmpty }.sorted { a, b in
            if a.requiresRelief() != b.requiresRelief() { return a.requiresRelief() }
            return a.final.fatigue > b.final.fatigue
        }
    }

    func staffingQuality() -> Int {
        let working = lines.filter { $0.slot != nil }
        guard !working.isEmpty else { return 0 }
        let average = working.reduce(0) { $0 + $1.satisfaction } / working.count
        let rushPenalty = min(20, peakMiss * 25 / working.count)
        let reliefPenalty = working.filter { $0.requiresRelief() }.count * 30 / working.count
        return max(0, average - rushPenalty - reliefPenalty)
    }

    func expenseItems() -> [(String, Int)] {
        let breaks = lines.filter { $0.slot != nil }.count * breakMinutes / 10
        let lessons = lines.filter { $0.course != nil }.count * 8
        let coaching = lines.filter { $0.coachedBy != nil }.count * 3
        return [("Break cover", breaks), ("Classes", lessons), ("Mentor time", coaching)]
    }

    func closeout() -> RotationDay {
        let quality = staffingQuality()
        let cost = min(180, expenseItems().reduce(0) { $0 + $1.1 })
        let relieved = lines.filter { $0.requiresRelief() }.count
        let missed = lines.filter(\.declined).count
        let fatigue = lines.reduce(0) { $0 + $1.final.fatigue } / max(1, lines.count)
        let morale = lines.reduce(0) { $0 + $1.final.morale } / max(1, lines.count)
        let experience = WakeDepartment.allCases.reduce(0) { $0 + trainingDelta($1) }
        return RotationDay(day: day, quality: quality, cost: cost, fatigue: fatigue, morale: morale,
                           relief: relieved, declined: missed, skills: experience)
    }

    func equityReport() -> [(String, String)] {
        let hours = lines.map { $0.final.shifts * 8 + $0.final.trainingHours }
        let nights = lines.map { $0.final.nights }
        let requested = lines.filter { $0.slot?.period == $0.member.preference }.count
        let active = lines.filter { $0.slot != nil }.count
        return [("Hours per person", "\(hours.min() ?? 0)–\(hours.max() ?? 0)"),
                ("Evening shifts", "\(nights.min() ?? 0)–\(nights.max() ?? 0)"),
                ("Preferred shift today", "\(requested) of \(active)"),
                ("Peak gaps", "\(peakMiss)")]
    }
}

enum DutyFilter: String, CaseIterable {
    case all = "All hands", off = "Resting", classList = "Training", alerts = "Review", leads = "Shift leads"
    func includes(_ line: DutyLine) -> Bool {
        switch self {
        case .all: true
        case .off: line.slot == nil && line.course == nil
        case .classList: line.course != nil || line.coachedBy != nil
        case .alerts: !line.flags().isEmpty
        case .leads: line.slot?.lead == true
        }
    }
}
