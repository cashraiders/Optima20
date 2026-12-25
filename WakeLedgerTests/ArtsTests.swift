import XCTest
@testable import cruiseshipmanager

final class ArtsTests: XCTestCase {
    private func passage(_ route: WakeRoute = .aegean, days: Int = 7) -> WakeVoyage {
        WakeVoyage.embark(name: "House & court", route: route, days: days, seed: 414)
    }

    func testTourContractsAcrossFourRoutesIncludingLateEnrollment() throws {
        for route in [WakeRoute.aegean, .adriatic, .riviera, .nordic] {
            var voyage = passage(route, days: 14)
            voyage.day = 3
            var theatre = StageStation.initial(voyage)
            var sports = ClubStation.initial(voyage)
            theatre.fillTour(voyage)
            sports.rotate(voyage)
            for day in 3...14 {
                theatre.plan.time = StageTime.allCases[day % 5]
                theatre.plan.venue = StageVenue.allCases[day % 3]
                theatre.rig.repair = theatre.rig.repairList(show: theatre.plan.show, runs: theatre.plan.starts().count).first
                sports.kit.prepare(sports.league, lessons: sports.academy.lessons)
                voyage.stage = theatre
                voyage.club = sports
                try theatre.validate(for: voyage)
                try sports.validate(for: voyage)
                let quote = voyage.settlement()
                XCTAssertEqual(quote.lines.count, 2)
                let run = theatre.night(voyage)
                let club = sports.simulate(voyage)
                let expected = club.record(voyage, league: sports.league)
                XCTAssertEqual(quote.lines.first(where: { $0.office == .stage })?.quote.summary, run.review().notice())
                XCTAssertEqual(quote.lines.first(where: { $0.office == .club })?.quote.cost, expected.cost)
                XCTAssertLessThanOrEqual(quote.extra, 360)
                theatre.close(voyage)
                sports.close(voyage)
                theatre.close(voyage)
                sports.close(voyage)
                XCTAssertEqual(theatre.log.last, run.review())
                XCTAssertEqual(sports.log.last, expected)
                if day == 14 { voyage.isComplete = true } else { voyage.openNextWatch() }
                try theatre.validate(for: voyage)
                try sports.validate(for: voyage)
            }
            XCTAssertEqual(theatre.log.count, 12)
            XCTAssertEqual(sports.log.count, 12)
            XCTAssertEqual(try JSONDecoder().decode(ClubStation.self, from: JSONEncoder().encode(sports)), sports)
            XCTAssertEqual(try JSONDecoder().decode(StageStation.self, from: JSONEncoder().encode(theatre)), theatre)
        }
    }

    func testPinnedRolesReliefRestAndRecovery() throws {
        let v = passage()
        var stage = StageStation.initial(v)
        stage.company.request(.ari, as: .story)
        stage.company.request(.li, as: .movement)
        stage.company.request(.li, as: .story)
        XCTAssertEqual(stage.company.job(.ari), .movement)
        let run = stage.night(v)
        XCTAssertEqual(run.cast.members[.story], .li)
        XCTAssertTrue(run.cueSheet().contains("Li"))
        stage.castRelief(.li, on: run)
        XCTAssertNil(stage.night(v).cast.role(of: .li))
        XCTAssertEqual(stage.company.people[.li]?.rest, true)
        XCTAssertEqual(stage.company.fatigueOrder().count, 6)
        for person in StageArtist.allCases { stage.company.dayOff(person, enabled: true) }
        let canceled = stage.night(v)
        XCTAssertEqual(canceled.review().mood, -4)
        XCTAssertFalse(canceled.call.warnings(plan: stage.plan, cast: canceled.cast).isEmpty)
        stage.plan.time = .workshop
        XCTAssertEqual(stage.outcome(for: v).mood, 0)
        stage.close(v)
        XCTAssertTrue(stage.company.people.values.allSatisfy { !$0.rest && $0.strain == 0 })
    }

    func testSeatsUnderCapacityAndCabinPriority() throws {
        let v = passage()
        var stage = StageStation.initial(v)
        stage.plan.time = .double
        stage.plan.venue = .lounge
        stage.tickets.channel = .host
        stage.tickets.focus = .families
        stage.tickets.promote(.leisure)
        stage.matchHolds(v)
        try stage.validate(for: v)
        let run = stage.night(v)
        XCTAssertEqual(run.houses.count, 2)
        for house in run.houses {
            let places = StageZone.allCases.flatMap { house.seatedOrder($0) }
            XCTAssertEqual(places.count, house.capacity)
            XCTAssertEqual(places.compactMap { $0 }.count + house.remaining(), house.capacity)
            XCTAssertTrue(HotelParty.allCases.allSatisfy { house.waiting($0) >= 0 })
        }
        let season = StageSeason(records: [run.review()])
        XCTAssertEqual(season.attendance(), run.review().seats)
        XCTAssertTrue(season.journal().contains("Quote"))
        XCTAssertNotNil(season.favorite(.families))
        XCTAssertGreaterThan(season.expense(per: true), 0)
        XCTAssertEqual(season.streak(), run.review().mood > 0 ? 1 : 0)
        XCTAssertEqual(season.soldOut().count, run.review().queue > 0 ? 1 : 0)
        XCTAssertEqual(stage.campaignOptions(v).count, 3)
    }

    func testMembershipsConservePhysicalSeatsAndExpire() throws {
        var v = passage()
        var stage = StageStation.initial(v)
        stage.plan.time = .double
        stage.membership.issue(8, to: .families, through: 2, voyage: v)
        stage.membership.issue(8, to: .couples, through: 1, voyage: v)
        stage.membership.issue(8, to: .leisure, through: 3, voyage: v)
        stage.membership.reserveFront = true
        stage.membership.outreach = true
        XCTAssertNil(stage.membership.counts[.leisure])
        XCTAssertTrue(stage.membership.allocation(.families, day: 1).contains("16 seat-days"))
        let performance = stage.night(v)
        XCTAssertEqual(performance.houses.first?.members[.families], 8)
        XCTAssertEqual(performance.houses.last?.members[.families] ?? 0, 0)
        let dry = stage.subscriptionForecast(v)
        XCTAssertEqual(dry.count, 7)
        XCTAssertEqual(dry[0].expected(1), 16)
        XCTAssertLessThanOrEqual(dry[0].expected(2), 8)
        XCTAssertEqual(dry[2].expected(3), 0)
        v.allocations[.entertainment]?.crew = 0
        let outage = stage.subscriptionForecast(v)
        XCTAssertEqual(outage[0].atRisk().count, 2)
        XCTAssertTrue(outage[0].followUp().contains("8 missed"))
        stage.close(v)
        v.openNextWatch()
        XCTAssertEqual(stage.membership.counts[.families], 4)
        XCTAssertNil(stage.membership.counts[.couples])
        stage.rewardAudience(v)
        try stage.validate(for: v)
    }

    func testTourFrontierAndProductionForecast() throws {
        var v = passage(days: 5)
        v.hotel = .initial(v)
        v.club = .initial(v)
        var stage = StageStation.initial(v)
        stage.plan.rotation = true
        stage.rig.wear[.mics] = 90
        stage.maintenance(v, reserve: 1000)
        let options = stage.compare(v, goal: .seats, room: nil)
        XCTAssertEqual(Set(options.map(\.id)).count, 72)
        let recommended = stage.shortlist(options, cap: 180)
        XCTAssertFalse(recommended.isEmpty)
        for item in recommended {
            XCTAssertFalse(options.contains { $0.dominates(item) })
        }
        for goal in StageGoal.allCases {
            XCTAssertNotNil(recommended.sorted { $0.better($1, goal: goal) }.first)
        }
        stage.setBill(.mist, day: 2, voyage: v)
        let predicted = stage.previewTour(v)
        XCTAssertEqual(predicted.records[1].show, .mist)
        for _ in 1...v.days {
            stage.close(v)
            v.openNextWatch()
        }
        XCTAssertEqual(stage.log, predicted.records)
    }

    func testCircleScheduleHasUniqueOpponentsAndReturnMatches() throws {
        var pairs = Set<Set<ClubTeam>>()
        for round in 0..<5 {
            let games = ClubPair.fixtures(round)
            XCTAssertEqual(Set(games.flatMap { [$0.home, $0.away] }), Set(ClubTeam.allCases))
            let reverse = ClubPair.fixtures(round + 5)
            for (index, pair) in games.enumerated() {
                XCTAssertTrue(pairs.insert([pair.home, pair.away]).inserted)
                XCTAssertEqual(pair.away, reverse[index].home)
                XCTAssertEqual(pair.home, reverse[index].away)
            }
        }
        XCTAssertEqual(pairs.count, 15)
    }

    func testLeagueTableMatchesAllGamesAndForecast() throws {
        var v = passage(days: 5)
        var club = ClubStation.initial(v)
        club.plan.ground = .indoor
        club.league.game = .toss
        club.league.showcase = club.marquee()?.home
        club.setGame(.hoops, on: 3, voyage: v)
        let forecast = club.forecast(v, days: 5)
        for _ in 1...5 { club.close(v); v.openNextWatch() }
        XCTAssertEqual(forecast.season.records, club.log)
        let season = ClubSeason(records: club.log)
        XCTAssertFalse(season.highlights(40).isEmpty)
        XCTAssertTrue(season.podium().contains("league"))
        XCTAssertFalse(season.watchList(.toss).isEmpty)
        XCTAssertTrue(season.records[0].bulletin().contains("Day 1"))
        let rows = season.table()
        let leader = try XCTUnwrap(rows.first)
        XCTAssertEqual(rows.map(\.made).reduce(0,+), rows.map(\.against).reduce(0,+))
        for row in rows {
            XCTAssertFalse(row.path(to: leader, remaining: 0).isEmpty)
            XCTAssertEqual(row.played, club.rounds)
            XCTAssertEqual(season.climb(row.team).count, club.rounds)
            XCTAssertGreaterThanOrEqual(season.comeback(row.team), 0)
            XCTAssertFalse(season.pointsPerRound(row.team).isEmpty)
            XCTAssertFalse(row.team.form(season.games).isEmpty)
            XCTAssertLessThanOrEqual(row.team.hotStreak(season.games), row.won)
        }
        let pair = ClubPair.fixtures(0)[0]
        XCTAssertEqual(season.rivalry(pair.home, opponent: pair.away).played, 1)
        XCTAssertNotNil(season.matchDay(pair))
        for player in club.players { XCTAssertEqual(club.recent(player.id).count, player.starts) }
        for award in ClubPrize.allCases {
            let medalists = club.medalists(award, age: nil)
            let first = try XCTUnwrap(medalists.first)
            XCTAssertTrue(club.certificate(first, prize: award, route: v.route).contains(first.badge()))
        }
    }

    func testClinicPlacementAndBenchLimits() throws {
        var v = passage()
        v.stage = .initial(v)
        v.stage?.plan.time = .matinee
        v.shore = .initial(v)
        var club = ClubStation.initial(v)
        club.academy.assignCoaches(ClubConditions(station: club, voyage: v))
        club.academy.lessons[0].group = .junior
        club.academy.invite(0, to: club.academy.lessons[0], members: club.players)
        club.league.rest(0, enabled: true)
        club.league.rest(1, enabled: true)
        XCTAssertFalse(club.league.canBench(2))
        club.league.captain(1, for: .red)
        let run = club.simulate(v)
        let entries = run.sessions.flatMap(\.attended)
        XCTAssertEqual(Set(entries).count, entries.count)
        XCTAssertEqual(run.sessions.first?.attended.first, 0)
        XCTAssertFalse(run.games.flatMap(\.players).contains(0))
        XCTAssertEqual(run.games.first?.players.first(where: ClubTeam.red.roster().contains), 1)
        XCTAssertEqual(run.reached().count, entries.count + run.games.count * 6 - run.doubleDuty().count)
        XCTAssertEqual(ClubAge.allCases.reduce(0) { $0 + run.byAge($1) }, run.reached().count)
        XCTAssertEqual(run.risks(0).count, 30)
        for clinic in run.sessions {
            XCTAssertLessThanOrEqual(clinic.attended.count, clinic.limit)
            XCTAssertFalse(clinic.lesson.title().isEmpty)
            for id in clinic.attended { XCTAssertGreaterThanOrEqual(clinic.gain(club.players[id]), 0) }
        }
        club.widenAccess(v)
        club.league.giveRespite(club.players, threshold: 0)
        XCTAssertEqual(club.league.bench.count, 12)
        try club.validate(for: v)
    }

    func testStormFallbackAndTournamentComparison() throws {
        var v = passage(.nordic)
        var club = ClubStation.initial(v)
        let trials = club.options(v, days: 3)
        XCTAssertEqual(Set(trials.map(\.id)).count, 12)
        for goal in ClubObjective.allCases {
            let sorted = trials.sorted { $0.beats($1, goal: goal) }
            XCTAssertGreaterThanOrEqual(sorted[0].score(goal), sorted[11].score(goal))
            XCTAssertTrue(sorted[0].impact().contains("rounds"))
        }
        v.allocations[.pools]?.crew = 0
        XCTAssertFalse(club.simulate(v).day.findings(club.league).isEmpty)
        club.plan.extraCrew = true
        club.plan.ground = .indoor
        XCTAssertTrue(club.simulate(v).games.isEmpty)
        v.allocations[.pools]?.crew = 1
        XCTAssertEqual(club.simulate(v).games.count, 3)
        club.kit.damage[.bowls] = 6
        club.kit.stock[.bowls] = 4
        club.kit.prepare(club.league, lessons: club.academy.lessons)
        XCTAssertGreaterThanOrEqual(club.kit.ready(false)[.bowls] ?? 0, 6)
        XCTAssertGreaterThan(club.kit.price(.bowls, port: true), 0)
    }

    func testRejectsBrokenCadenceTamperedAccountsAndForeignPlayers() throws {
        var voyage = passage()
        var club = ClubStation.initial(voyage)
        var stage = StageStation.initial(voyage)
        club.close(voyage)
        stage.close(voyage)
        XCTAssertThrowsError(try stage.validate(for: voyage))
        voyage.openNextWatch()
        try stage.validate(for: voyage)
        try club.validate(for: voyage)
        stage.membership.expiry[.families] = 1
        XCTAssertThrowsError(try stage.validate(for: voyage))
        stage.membership.expiry.removeAll()
        stage.tickets.priority = [.families]
        XCTAssertThrowsError(try stage.validate(for: voyage))
        club.league.captains[.red] = 29
        XCTAssertThrowsError(try club.validate(for: voyage))
        club.league.captains.removeAll()
        club.players[0].starts = 7
        XCTAssertThrowsError(try club.validate(for: voyage))
    }

    func testStageAudienceAndClubInterferenceUseSamePublishedTimes() throws {
        var route = passage(.riviera)
        var stage = StageStation.initial(route)
        stage.plan.time = .supper
        stage.plan.show = .tale
        stage.plan.talk = true
        var club = ClubStation.initial(route)
        club.plan.earlyGame = true
        route.stage = stage
        route.club = club
        let hit = club.simulate(route)
        let seats = stage.plan.occupancyClash(route, start: 1080, party: .families)
        XCTAssertEqual(seats, 12)
        route.club?.league.play = false
        XCTAssertEqual(stage.plan.occupancyClash(route, start: 1080, party: .families), 0)
        route.club?.league.play = true
        route.club?.kit.stock[club.league.game] = 0
        XCTAssertEqual(stage.plan.occupancyClash(route, start: 1080, party: .families), 0)
        route.club = club
        route.allocations[.entertainment]?.crew = 0
        XCTAssertGreaterThan(club.simulate(route).demand, hit.demand)
        route.allocations[.entertainment]?.crew = 4
        stage.plan.time = .night
        route.stage = stage
        XCTAssertGreaterThan(club.simulate(route).demand, hit.demand)
        XCTAssertEqual(stage.plan.occupancyClash(route, start: 1260, party: .families), 0)
        route.cash = route.plannedSpend + 13
        let settlement = route.settlement()
        XCTAssertEqual(settlement.extra, 13)
        XCTAssertTrue(settlement.lines.allSatisfy { $0.effect < 0 && $0.paid < $0.quote.cost })
        let scheduled = ClubPair.fixtures(0)
        XCTAssertTrue(scheduled[0].banner().contains(scheduled[0].home.rawValue))
    }

    func testPausedRoundsAndWeatherCancellationsCarryNoPhantomStats() throws {
        var voyage = passage(.nordic)
        var club = ClubStation.initial(voyage)
        club.plan.ground = .indoor
        club.league.play = false
        for index in club.academy.lessons.indices { club.academy.lessons[index].open = false }
        let empty = club.simulate(voyage)
        XCTAssertTrue(empty.reached().isEmpty)
        XCTAssertEqual(empty.mood, 0)
        club.close(voyage)
        voyage.openNextWatch()
        try club.validate(for: voyage)
        XCTAssertEqual(club.rounds, 0)
        XCTAssertEqual(ClubTeam.red.form([]), "No results")
        XCTAssertTrue(club.medalists(.victory, age: .adult).isEmpty)
        club.league.play = true
        club.league.selection = .youth
        XCTAssertEqual(club.simulate(voyage).games.map(\.pair), ClubPair.fixtures(0))
        var stage = StageStation.initial(voyage)
        let storm = HarborAir(wind: 32, rain: 90, warmth: 11, swell: 23, visibility: 4, tidePeak: 600)
        stage.plan.venue = .deck
        XCTAssertEqual(stage.plan.hall(storm), .lounge)
        stage.plan.fallback = false
        XCTAssertNil(stage.plan.hall(storm))
        XCTAssertFalse(club.plan.permit(storm))
        stage.plan.time = .workshop
        stage.membership.issue(3, to: .explorers, through: 4, voyage: voyage)
        stage.close(voyage)
        XCTAssertEqual(stage.membership.counts[.explorers], 3)
        XCTAssertEqual(stage.log.last?.seats, 0)
        XCTAssertEqual(stage.log.last?.appraisal(.explorers), "No requests")
    }

    func testRejectsOversizeOrdersAndMembershipDatesBeforeArithmetic() throws {
        let v = passage(days: 3)
        var club = ClubStation.initial(v)
        club.kit.damage[.bowls] = Int.max
        XCTAssertThrowsError(try club.validate(for: v))
        club.kit.damage.removeAll()
        club.academy.lessons[0].minutes = Int.min
        XCTAssertThrowsError(try club.validate(for: v))
        club.academy = ClubAcademy()
        club.league.bench = [0, 1, 2]
        XCTAssertThrowsError(try club.validate(for: v))
        var stage = StageStation.initial(v)
        stage.membership.issue(5, to: .families, through: 4, voyage: v)
        XCTAssertTrue(stage.membership.counts.isEmpty)
        stage.membership.counts[.families] = Int.max
        stage.membership.expiry[.families] = 2
        XCTAssertThrowsError(try stage.validate(for: v))
        stage.membership = StageMembership()
        stage.tour[1] = .dance
        XCTAssertThrowsError(try stage.validate(for: v))
        stage.tour.removeAll()
        stage.company.requests = [.story: .ari, .movement: .ari]
        XCTAssertThrowsError(try stage.validate(for: v))
    }
}
