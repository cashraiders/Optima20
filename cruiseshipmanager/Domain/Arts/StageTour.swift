import Foundation

enum StageGoal: String, CaseIterable {
    case seats = "Reach", reviews = "Reviews", value = "Economy", fatigue = "Protect cast"
}

struct StageBid: Identifiable {
    let program: StageProgram
    let report: StageReview
    let strain: Int
    var id: String { program.show.rawValue + program.time.rawValue + program.venue.rawValue }

    func rank(_ goal: StageGoal) -> Int {
        let baseline = report.seats > 0 ? 10000 : 0
        switch goal {
        case .seats: return baseline + report.seats * 100 + report.weightedRating()
        case .reviews: return baseline + report.weightedRating() * 200 + report.seats
        case .value: return baseline + 100 * report.seats / max(1, report.expense)
        case .fatigue: return baseline - strain * 100 + report.seats
        }
    }

    func better(_ other: Self, goal: StageGoal) -> Bool {
        if rank(goal) != other.rank(goal) { return rank(goal) > other.rank(goal) }
        if report.expense != other.report.expense { return report.expense < other.report.expense }
        return id < other.id
    }

    func dominates(_ other: Self) -> Bool {
        let noWorse = report.seats >= other.report.seats && report.expense <= other.report.expense &&
            report.weightedRating() >= other.report.weightedRating() && strain <= other.strain
        return noWorse && (report.seats > other.report.seats || report.expense < other.report.expense ||
            report.weightedRating() > other.report.weightedRating() || strain < other.strain)
    }
}

struct StageSeason {
    let records: [StageReview]

    func attendance(_ party: HotelParty? = nil) -> Int {
        if let party { return records.reduce(0) { $0 + $1.audience[party, default: 0] } }
        return records.reduce(0) { $0 + $1.seats }
    }

    func lost(_ party: HotelParty) -> Int {
        records.reduce(0) { $0 + $1.demand[party, default: 0] } - attendance(party)
    }

    func expense(per hundred: Bool) -> Int {
        let sum = records.reduce(0) { $0 + $1.expense }
        return hundred ? sum * 100 / max(1, attendance()) : sum
    }

    func favorite(_ party: HotelParty) -> StageReview? {
        records.filter { $0.audience[party, default: 0] > 0 }
            .max { $0.ratings[party, default: 0] < $1.ratings[party, default: 0] }
    }

    func soldOut() -> [StageReview] {
        records.filter { $0.queue > 0 && $0.played > 0 }.sorted { $0.queue > $1.queue }
    }

    func streak() -> Int {
        var best = 0, current = 0
        for night in records {
            current = night.mood > 0 ? current + 1 : 0
            best = max(best, current)
        }
        return best
    }

    func journal() -> String {
        let headline = "Tour · \(attendance()) admissions · $\(expense(per: false)) quoted"
        return ([headline] + records.map { $0.pressLine() }).joined(separator: "\n\n")
    }
}

extension StageStation {
    func bid(_ proposal: StageProgram, voyage: WakeVoyage) -> StageBid {
        var trial = self
        trial.plan = proposal
        let run = trial.night(voyage)
        let people = run.forecastStrain(company)
        return StageBid(program: proposal, report: run.review(), strain: people.people.values.map(\.strain).max() ?? 0)
    }

    func compare(_ voyage: WakeVoyage, goal: StageGoal, room: StageVenue?) -> [StageBid] {
        var choices: [StageBid] = []
        var trial = plan
        for venue in StageVenue.allCases where room == nil || room == venue {
            trial.venue = venue
            for time in StageTime.allCases where time != .workshop {
                trial.time = time
                for title in StageShow.allCases {
                    trial.show = title
                    choices.append(bid(trial, voyage: voyage))
                }
            }
        }
        return choices.sorted { $0.better($1, goal: goal) }
    }

    func shortlist(_ choices: [StageBid], cap: Int) -> [StageBid] {
        let eligible = choices.filter { $0.report.expense <= cap && $0.report.seats > 0 }
        return eligible.filter { candidate in !eligible.contains { $0.dominates(candidate) } }
    }

    func previewTour(_ voyage: WakeVoyage) -> StageSeason {
        var projected = self
        var route = voyage
        while !route.isComplete, route.day <= route.days {
            projected.close(route)
            if route.day == route.days { break }
            route.openNextWatch()
        }
        return StageSeason(records: Array(projected.log.dropFirst(log.count)))
    }

    mutating func fillTour(_ voyage: WakeVoyage) {
        var trial = self
        trial.plan.rotation = true
        trial.tour.removeAll()
        let forecast = trial.previewTour(voyage)
        for record in forecast.records.dropFirst() { tour[record.day] = record.show }
    }

    mutating func maintenance(_ voyage: WakeVoyage, reserve: Int) {
        let alternatives = StageEquipment.allCases.filter { rig.wear[$0, default: 0] > 0 }
        var best = self
        best.rig.repair = nil
        var result = best.previewTour(voyage)
        for part in alternatives {
            var trial = self
            trial.rig.repair = part
            let season = trial.previewTour(voyage)
            let score = season.records.reduce(0) { $0 + $1.quality }
            if season.expense(per: false) <= reserve && score > result.records.reduce(0, { $0 + $1.quality }) {
                best = trial
                result = season
            }
        }
        rig.repair = best.rig.repair
    }

    func campaignOptions(_ voyage: WakeVoyage) -> [(StageChannel, StageReview)] {
        StageChannel.allCases.map { medium in
            var trial = self
            trial.tickets.channel = medium
            return (medium, trial.night(voyage).review())
        }.sorted { $0.1.seats > $1.1.seats }
    }
}
