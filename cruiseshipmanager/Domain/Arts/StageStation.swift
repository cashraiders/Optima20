import Foundation

struct StageReview: Codable, Equatable, Identifiable {
    let day: Int
    let show: StageShow
    let venue: StageVenue?
    let requested, played, prepared, quality: Int
    let expense: Int
    var mood: Int
    let demand, audience, ratings: [HotelParty: Int]
    var id: Int { day }
    var seats: Int { audience.values.reduce(0,+) }
    var queue: Int { demand.values.reduce(0,+) - seats }

    func check(_ expected: Int) throws {
        guard expected == day, (0...2).contains(requested), (0...requested).contains(played),
              (0...100).contains(quality), (0...100).contains(prepared),
              (0...180).contains(expense), (-4...2).contains(mood),
              demand.count == 4, audience.count == 4, ratings.count == 4 else { throw WakeArchiveFault.invalid }
        for party in HotelParty.allCases {
            guard let count = demand[party], let guests = audience[party], let score = ratings[party],
                  (0...50).contains(count), (0...count).contains(guests),
                  (0...100).contains(score) else { throw WakeArchiveFault.invalid }
        }
        guard seats <= played * 74, played == 0 || venue != nil, mood == effect() else { throw WakeArchiveFault.invalid }
    }

    func effect() -> Int {
        guard requested > 0 else { return 0 }
        if played == 0 { return -4 }
        if seats == 0 { return -2 }
        let response = weightedRating()
        let goodwill = response >= 86 ? 2 : response >= 75 ? 1 : response >= 60 ? 0 : response >= 45 ? -1 : -2
        return max(-4, goodwill - (requested - played) - (queue > seats / 2 ? 1 : 0))
    }

    func weightedRating() -> Int {
        let total = audience.reduce(0) { $0 + ratings[$1.key, default: 0] * $1.value }
        return total / max(1, seats)
    }

    func notice() -> String {
        if requested == 0 { return "\(show.rawValue) rehearsal · \(prepared)% ready." }
        return "\(show.rawValue) · \(played)/\(requested) shows · \(seats) admitted · \(queue) missed · \(weightedRating())/100."
    }

    func appraisal(_ party: HotelParty) -> String {
        guard demand[party, default: 0] > 0 else { return "No requests" }
        guard audience[party, default: 0] > 0 else { return "Turned away" }
        switch ratings[party, default: 0] {
        case 85...: return "Standing ovation"
        case 70...: return "Warm reception"
        case 50...: return "Polite applause"
        default: return "Early departures"
        }
    }

    func pressLine() -> String {
        let head = "Day \(day) · \(notice())"
        let list = HotelParty.allCases.map { "\($0.rawValue) · \(appraisal($0))" }
        return ([head] + list + ["Quote $\(expense) · \(mood) mood"]).joined(separator: "\n")
    }
}

struct StageNight {
    let day: Int
    let program: StageProgram
    let call: StageCall
    let cast: StageCast
    let rig: StageRig
    let tickets: StageTickets
    let houses: [StageHouse]
    let repeated, readiness: Int
    let care: Bool
    let membership: StageMembership

    func expenses() -> [(String, Int)] {
        let runs = call.starts.count
        return [("Memberships", membership.invoice(houses)),
                ("Rights", program.show.rights(runs, repeats: repeated)),
                ("Hire", call.venue?.hire(runs: runs) ?? 0),
                ("Technicians & rig", rig.quote(runs: runs)),
                ("Company", call.drill / 5 + 6 * runs + (care ? 10 : 0)),
                ("Campaign", program.starts().isEmpty ? 0 : tickets.channel.cost(tickets.focus)),
                ("Talkback", program.talk ? 6 * runs : 0)]
    }

    func critique() -> Int {
        guard !call.starts.isEmpty else { return 0 }
        let craft = cast.points / 4
        let equipment = rig.output(program.show, hands: call.hands)
        return (craft * 4 + readiness * 3 + equipment * 3) / 10
    }

    func reaction(_ party: HotelParty) -> Int {
        guard let venue = call.venue else { return 0 }
        var score = 0, count = 0
        for house in houses {
            let view = house.viewScore(party: party, policy: tickets, hall: venue, lights: rig.lightLevel(call.hands))
            let seats = house.admitted(party)
            let interest = program.show.affinity(party) / 10 + (program.talk && party == .explorers ? 5 : 0)
            let burden = program.crowdPenalty(party: party, start: house.start) / 3 + min(24, repeated * 4)
            let mark = critique() * 2 / 3 + view / 3 + interest - burden
            score += seats * min(100, max(0, mark))
            count += seats
        }
        return score / max(1, count)
    }

    func review() -> StageReview {
        var demand: [HotelParty: Int] = [:], audience: [HotelParty: Int] = [:], ratings: [HotelParty: Int] = [:]
        for party in HotelParty.allCases {
            demand[party] = houses.reduce(0) { $0 + $1.demand[party, default: 0] }
            audience[party] = houses.reduce(0) { $0 + $1.admitted(party) }
            ratings[party] = reaction(party)
        }
        var result = StageReview(day: day, show: program.show, venue: call.venue, requested: houses.count,
                                 played: call.starts.count, prepared: readiness, quality: critique(),
                                 expense: min(180, expenses().reduce(0) { $0 + $1.1 }), mood: 0,
                                 demand: demand, audience: audience, ratings: ratings)
        result.mood = result.effect()
        return result
    }

    func forecastStrain(_ company: StageCompany) -> StageCompany {
        var next = company
        next.finish(cast, plan: program, runs: call.starts.count, drilled: call.drill)
        return next
    }

    func cueSheet() -> String {
        var lines = ["\(program.show.rawValue) · Day \(day)", call.venue?.rawValue ?? "Weather hold", cast.notice()]
        lines += call.timeline(plan: program).map { String(format: "%02d:%02d  %@", $0.0/60, $0.0%60, $0.1) }
        return lines.joined(separator: "\n")
    }
}

struct StageStation: StationProgram {
    let entered: Int
    var company: StageCompany
    var plan = StageProgram()
    var membership = StageMembership()
    var rig = StageRig()
    var tickets = StageTickets()
    var log: [StageReview] = []
    var tour: [Int: StageShow] = [:]

    static func initial(_ voyage: WakeVoyage) -> Self {
        var station = Self(entered: voyage.day, company: .board(voyage))
        station.plan.show = StageShow.allCases.max { $0.localDraw(voyage.route) < $1.localDraw(voyage.route) } ?? .clock
        return station
    }

    func validate(for voyage: WakeVoyage) throws {
        guard (3...14).contains(voyage.days), (1...voyage.days).contains(voyage.day),
              (1...voyage.day).contains(entered),
              log.count == voyage.day - entered + (voyage.isComplete ? 1 : 0),
              tour.keys.allSatisfy({ $0 > voyage.day && $0 <= voyage.days }) else { throw WakeArchiveFault.invalid }
        try company.check()
        try plan.check()
        try rig.check()
        try tickets.check()
        try membership.check(voyage)
        for (index, item) in log.enumerated() { try item.check(entered + index) }
    }

    func repertoire(_ show: StageShow) -> [StageReview] {
        log.filter { $0.show == show && $0.played > 0 }
    }

    func openingSkill(_ show: StageShow, day: Int) -> Int {
        guard let last = log.last(where: { $0.show == show }) else { return 62 - show.brief().rig / 4 }
        return max(28, last.prepared - 4 * (day - last.day))
    }

    func buzz(_ show: StageShow) -> Int {
        let recent = log.suffix(4).filter { $0.played > 0 }
        let reviews = recent.reduce(0) { $0 + $1.weightedRating() - 70 }
        let repeats = recent.filter { $0.show == show }.count
        return reviews / max(1, recent.count) / 2 - repeats * 9
    }

    func night(_ voyage: WakeVoyage) -> StageNight {
        let cast = company.casting(plan.show, load: plan.starts().count)
        let call = plan.call(voyage, cast: cast, rig: rig)
        let requests = tickets.requests(plan, voyage: voyage, buzz: buzz(plan.show))
        let interest = membership.honor(requests, plan: plan)
        let houses = plan.starts().map { start in
            tickets.distribute(start: start, capacity: call.starts.contains(start) ? call.seats : 0,
                               requests: interest[start] ?? [:], passes: start == plan.starts().first ? membership : nil)
        }
        let prep = plan.rehearsalGain(drilled: call.drill, preparation: openingSkill(plan.show, day: voyage.day))
        return StageNight(day: voyage.day, program: plan, call: call, cast: cast, rig: rig, tickets: tickets,
                          houses: houses, repeated: repertoire(plan.show).count, readiness: prep, care: company.care, membership: membership)
    }

    func outcome(for voyage: WakeVoyage) -> StationOutcome {
        let record = night(voyage).review()
        return StationOutcome(cost: record.expense, mood: record.mood, summary: record.notice())
    }

    mutating func close(_ voyage: WakeVoyage) {
        guard !voyage.isComplete, entered + log.count == voyage.day else { return }
        let run = night(voyage)
        let report = run.review()
        log.append(report)
        membership.reconcile(report, houses: run.houses)
        company = run.forecastStrain(company)
        rig.strike(plan.show, runs: run.call.starts.count)
        tickets.holds.removeAll()
        if let next = tour.removeValue(forKey: voyage.day + 1) { plan.show = next }
        else if plan.rotation { plan.show = nextBill(voyage) }
    }

    func nextBill(_ voyage: WakeVoyage) -> StageShow {
        StageShow.allCases.filter { $0 != plan.show }.max {
            appeal($0, voyage: voyage) < appeal($1, voyage: voyage)
        } ?? plan.show
    }

    func appeal(_ show: StageShow, voyage: WakeVoyage) -> Int {
        let fit = show.localDraw(voyage.route) + openingSkill(show, day: voyage.day + 1) / 3
        return fit + buzz(show) - repertoire(show).count * 9 + (show.brief().appeal == tickets.focus ? 10 : 0)
    }

    mutating func setBill(_ show: StageShow?, day: Int, voyage: WakeVoyage) {
        guard !voyage.isComplete, day >= voyage.day && day <= voyage.days else { return }
        if day == voyage.day {
            if let show { plan.show = show }
        } else { tour[day] = show }
    }

    mutating func castRelief(_ person: StageArtist, on run: StageNight) {
        guard let role = run.cast.role(of: person),
              let sub = company.relief(person, cast: run.cast, plan: plan) else { return }
        company.dayOff(person, enabled: true)
        company.request(sub, as: role)
    }

    mutating func matchHolds(_ voyage: WakeVoyage) {
        let run = night(voyage)
        guard let busy = run.houses.max(by: { $0.demand.values.reduce(0,+) < $1.demand.values.reduce(0,+) }) else { return }
        tickets.share(busy.demand, seats: busy.capacity)
    }
}
