import Foundation

enum SurveyAim: String, CaseIterable {
    case quality = "Evidence", outreach = "Guests", efficiency = "Value", new = "Discoveries"

    func grade(_ row: SurveyDay, archive: SurveyAtlas) -> Int {
        let reach = row.gallery + row.classes
        let evidence = row.finds.reduce(0) { $0 + $1.quality }
        switch self {
        case .quality: return evidence + row.accepted.count * 24 + row.rating
        case .outreach: return reach * 3 + row.rating
        case .efficiency: return (reach * 3 + evidence) * 100 / max(1, row.charge)
        case .new:
            let missing = Set(archive.missing())
            let added = Set(row.finds.map(\.kind)).intersection(missing)
            return added.count * 100 + row.accepted.count * 20 + evidence / 10
        }
    }

    func prefers(_ a: SurveyTrial, _ b: SurveyTrial) -> Bool {
        if a.score != b.score { return a.score > b.score }
        if a.result.charge != b.result.charge { return a.result.charge < b.result.charge }
        return a.id < b.id
    }
}

struct SurveyTrial: Identifiable {
    let program: SurveyProgram
    let result: SurveyDay
    let id: String
    let score: Int

    func delta(_ row: SurveyDay) -> String {
        let visits = result.classes + result.gallery - row.classes - row.gallery
        let price = result.charge - row.charge
        return "\(visits >= 0 ? "+" : "")\(visits) visits · \(price >= 0 ? "+" : "")\(price) USD"
    }
}

struct SurveyTrials {
    let field: SurveyField
    let gear: SurveyKit
    let library: SurveyLibrary
    let program: SurveyProgram
    let aim: SurveyAim
    let atlas: SurveyAtlas

    init(_ station: SurveyStation, field: SurveyField, aim: SurveyAim) {
        self.field = field
        self.aim = aim
        program = station.program
        gear = station.log.last?.closing ?? SurveyKit()
        library = station.library()
        atlas = SurveyAtlas(findings: library.published, route: field.route)
    }

    func measure(_ alternative: SurveyProgram, title: String) -> SurveyTrial {
        let row = alternative.run(field, gear: gear, library: library).record
        let score = aim.grade(row, archive: atlas)
        return SurveyTrial(program: alternative, result: row, id: title, score: score)
    }

    func stationOptions(_ slot: SurveySlot) -> [SurveyTrial] {
        SurveyMethod.allCases.flatMap { method in
            method.candidates().map { kind in
                var alternative = program
                var session = alternative.sessions[slot.number]
                session.method = method
                session.target = kind
                session.blocks = max(1, session.blocks)
                alternative.sessions[slot.number] = session
                return measure(alternative, title: "\(method.rawValue) · \(kind.rawValue)")
            }
        }
    }

    func reviewOptions() -> [SurveyTrial] {
        SurveyQueue.allCases.flatMap { order in
            [false, true].map { peer in
                var alternative = program
                alternative.bench.queue = order
                alternative.bench.peerReview = peer
                return measure(alternative, title: "\(order.rawValue) · \(peer ? "paired" : "solo")")
            }
        }
    }

    func exhibitOptions() -> [SurveyTrial] {
        SurveyTheme.allCases.flatMap { theme in
            [false, true].map { labels in
                var alternative = program
                alternative.gallery.theme = theme
                alternative.gallery.labels = labels
                return measure(alternative, title: "\(theme.rawValue) · \(labels ? "labels" : "no labels")")
            }
        }
    }

    func durations(budget: Int) -> [SurveyTrial] {
        var options: [SurveyTrial] = []
        for dawn in 1...6 {
            for noon in 1...6 {
                let dusk = budget - dawn - noon
                if !(1...6).contains(dusk) { continue }
                var alternative = program
                alternative.sessions[0].blocks = dawn
                alternative.sessions[1].blocks = noon
                alternative.sessions[2].blocks = dusk
                options.append(measure(alternative, title: "\(dawn * 15) / \(noon * 15) / \(dusk * 15) min"))
            }
        }
        return options
    }

    func ranked(section: Int, slot: SurveySlot, budget: Int) -> [SurveyTrial] {
        let rows: [SurveyTrial]
        switch section {
        case 0: rows = stationOptions(slot)
        case 1: rows = reviewOptions()
        case 2: rows = exhibitOptions()
        default: rows = durations(budget: budget)
        }
        return rows.sorted(by: aim.prefers)
    }
}

struct ExpeditionReview {
    let log: [SurveyDay]
    let route: WakeRoute

    func totalVisits() -> Int {
        log.reduce(0) { $0 + $1.classes + $1.gallery }
    }

    func meanScore() -> Int {
        let visitors = log.reduce(0) { $0 + $1.gallery }
        return log.reduce(0) { $0 + $1.gallery * $1.rating } / max(1, visitors)
    }

    func spendPerVisit() -> String {
        let spend = log.reduce(0) { $0 + $1.charge }
        guard totalVisits() > 0 else { return "No visitors" }
        return String(format: "$%.2f", Double(spend) / Double(totalVisits()))
    }

    func hitRate() -> Int {
        let runs = log.reduce(0) { $0 + $1.ran }
        return log.flatMap(\.finds).count * 100 / max(1, runs)
    }

    func firstSuccess(_ goal: SurveyGoal, duration: Int) -> Int? {
        var library = SurveyLibrary()
        var history: [SurveyDay] = []
        for row in log {
            history.append(row)
            library.record(row)
            let atlas = SurveyAtlas(findings: library.published, route: route)
            if goal.score(atlas, log: history) >= goal.target(days: duration) { return row.day }
        }
        return nil
    }

    func longestSeries() -> Int {
        var count = 0, best = 0
        for day in log {
            count = day.finds.isEmpty ? 0 : count + 1
            best = max(best, count)
        }
        return best
    }

    func repeatVisits() -> Int {
        guard log.count > 1 else { return 0 }
        return zip(log, log.dropFirst()).reduce(0) { $0 + Set($1.0.shown).intersection($1.1.shown).count }
    }

    func demandPeak() -> SurveyDay? {
        log.max { $0.classes + $0.gallery < $1.classes + $1.gallery }
    }

    func lastSightings(_ kind: SurveyKind) -> [SurveyFind] {
        log.flatMap(\.finds).filter { $0.kind == kind }.sorted { $0.id > $1.id }
    }

    func opportunityDays(_ key: SurveyKind, voyage: WakeVoyage) -> [Int] {
        var future = voyage
        return (voyage.day...voyage.days).filter { _ in
            defer { future.openNextWatch() }
            let field = SurveyField(future)
            guard let slot = field.bestSlot(for: key) else { return false }
            return field.prevalence(key, slot: slot) >= 70
        }
    }
}
