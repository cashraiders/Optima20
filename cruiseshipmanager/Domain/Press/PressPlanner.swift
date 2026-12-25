import Foundation

enum PressObjective: String, CaseIterable {
    case reach = "Reach", growth = "Retention", thrift = "Efficiency"

    func points(_ issue: PressIssue) -> Int {
        let penalties = 8 * issue.held + issue.unused / 2
        let lift = issue.impact() * 12
        switch self {
        case .reach: return issue.audience() * 3 + lift - penalties
        case .growth: return issue.circulation() * 6 + issue.approval() - penalties
        case .thrift: return issue.audience() + lift - 2 * issue.expense - penalties
        }
    }

    func rank(_ candidates: [PressCandidate]) -> [PressCandidate] {
        candidates.sorted {
            let lhs = points($0.issue), rhs = points($1.issue)
            if lhs != rhs { return lhs > rhs }
            if $0.issue.expense != $1.issue.expense { return $0.issue.expense < $1.issue.expense }
            return $0.id < $1.id
        }
    }
}

struct PressCandidate: Identifiable {
    let id: String
    let lineup: PressLineup
    let copies: Int
    let door: Bool
    let digital: Bool
    let issue: PressIssue

    init(_ title: String, station: PressStation, brief: PressBrief) {
        id = title
        lineup = station.lineup
        copies = station.delivery.copies
        digital = station.delivery.digital
        door = station.delivery.door
        issue = PressEdition(station: station, brief: brief).issue
    }

    func changes(from station: PressStation) -> [String] {
        var lines: [String] = []
        if copies != station.delivery.copies { lines.append("\(copies) copies") }
        if door != station.delivery.door { lines.append(door ? "Add cabin delivery" : "Racks only") }
        if digital != station.delivery.digital { lines.append(digital ? "Switch screens on" : "Switch screens off") }
        if lineup.page != station.lineup.page { lines.append(lineup.page.rawValue) }
        if lineup.pitches != station.lineup.pitches {
            lines.append(lineup.pitches.map(\.beat.rawValue).joined(separator: " / "))
        }
        return lines
    }
}

struct PressPlanner {
    let station: PressStation
    let brief: PressBrief

    func rivalLeads() -> [PressCandidate] {
        station.lineup.pitches.map { pitch in
            var candidate = station
            candidate.lineup.promote(pitch.beat)
            return PressCandidate(pitch.beat.rawValue, station: candidate, brief: brief)
        }
    }

    func pageTrials() -> [PressCandidate] {
        PressPage.allCases.map { page in
            var trial = station
            trial.lineup.page = page
            let run = PressRun(trial.lineup, brief: brief, load: trial.load, recent: trial.recent())
            trial.lineup = run.reduceToFit(recent: trial.recent())
            return .init(page.rawValue, station: trial, brief: brief)
        }
    }

    func deliveryOptions(_ objective: PressObjective) -> [PressCandidate] {
        var selected: [PressCandidate] = []
        for door in [false, true] {
            for digital in [false, true] {
                var trial = station
                trial.delivery.door = door
                trial.delivery.digital = digital
                let route = door ? "Cabins" : "Racks"
                let title = digital ? route + " + screens" : route
                let candidates = stride(from: 0, through: 240, by: 10).map { count -> PressCandidate in
                    trial.delivery.copies = count
                    return PressCandidate(title, station: trial, brief: brief)
                }
                if let best = objective.rank(candidates).first { selected.append(best) }
            }
        }
        return selected
    }

    func forecast(_ voyage: WakeVoyage, refresh: Bool) -> [PressIssue] {
        guard !voyage.isComplete else { return [] }
        var copy = voyage
        var staff = station
        let initialCount = staff.log.count
        while !copy.isComplete && !Task.isCancelled {
            if refresh && copy.day > voyage.day {
                staff.lineup.rotate(PressBrief(copy), recent: staff.recent(), load: staff.load)
            }
            copy.press = staff
            let forecast = copy.forecast
            copy.projectDay(forecast)
            guard let next = copy.press else { break }
            staff = next
        }
        return Array(staff.log.dropFirst(initialCount))
    }

    func untilSupply(_ voyage: WakeVoyage) -> Int {
        let future = (voyage.day...voyage.days).first { $0 > voyage.day && voyage.isPortCall(day: $0) }
        return (future ?? voyage.days + 1) - voyage.day
    }
}

struct PressArchive {
    let issues: [PressIssue]

    func search(_ query: String, beat: PressBeat?) -> [PressIssue] {
        issues.reversed().filter { $0.includes(beat, query: query) }
    }

    func articles(by writer: PressWriter) -> [NewsClip] {
        issues.flatMap(\.clips).filter { $0.pitch.writer == writer }
    }

    func favorite(_ group: PressReader) -> PressIssue? {
        let ratings = issues.compactMap { issue -> (PressIssue, Int)? in
            guard let line = issue.readers.first(where: { $0.id == group }), line.reads > 0 else { return nil }
            return (issue, line.reads * line.satisfaction)
        }
        return ratings.max { $0.1 < $1.1 }?.0
    }

    func totalReads() -> Int {
        issues.reduce(0) { $0 + $1.audience() }
    }

    func returnRate() -> Int? {
        let copies = issues.reduce(0) { $0 + $1.printed }
        guard copies > 0 else { return nil }
        return 100 * issues.reduce(0) { $0 + $1.unused } / copies
    }

    func costPerHundred() -> Int? {
        let reads = totalReads()
        return reads > 0 ? 100 * issues.reduce(0) { $0 + $1.expense } / reads : nil
    }

    func gaps() -> [PressBeat] {
        let seen = Set(issues.flatMap { $0.clips.map(\.id) })
        return PressBeat.allCases.filter { !seen.contains($0) }
    }

    func busiestWriter() -> PressWriter? {
        let counts = PressWriter.allCases.map { ($0, articles(by: $0).count) }.filter { $0.1 > 0 }
        return counts.max { $0.1 < $1.1 }?.0
    }

    func flow(_ group: PressReader) -> [Int] {
        issues.compactMap { $0.readers.first { $0.id == group }?.returning }
    }

    func firstPaperShortage(for plan: PressDelivery) -> Int? {
        issues.first { $0.printed < plan.copies && !$0.clips.isEmpty }?.day
    }

    func report(_ name: String) -> String {
        var parts = ["The Wake  /  \(name)", "\(issues.count) editions · \(totalReads()) reads"]
        for issue in issues {
            let funds = "$\(issue.expense) quoted · \(issue.audience()) reads"
            parts.append("Day \(issue.day) · \(funds) · \(issue.circulation()) subscribers")
        }
        return parts.joined(separator: "\n")
    }
}

