import XCTest
@testable import cruiseshipmanager

final class PressTests: XCTestCase {
    let voyage = WakeVoyage.embark(name: "Print shop", route: .nordic, days: 14, seed: 414)

    func testBoundIssuesAndCashThroughEveryRoute() throws {
        for route in WakeRoute.allCases {
            var ship = WakeVoyage.embark(name: "Print shop", route: route, days: 14, seed: 1)
            ship.press = PressStation.initial(ship)
            let start = try XCTUnwrap(ship.press)
            let planner = PressPlanner(station: start, brief: PressBrief(ship))
            let fixed = planner.forecast(ship, refresh: false)
            let changing = planner.forecast(ship, refresh: true)
            XCTAssertEqual(fixed.count, ship.days)
            XCTAssertNotEqual(fixed, changing)
            for day in 1...ship.days {
                let step = ship.forecast
                XCTAssertEqual(step.offices.lines.first?.quote, fixed[day - 1].stationQuote())
                ship.projectDay(step)
                let station = try XCTUnwrap(ship.press)
                try station.validate(for: ship)
                let issue = try XCTUnwrap(station.log.last)
                XCTAssertEqual(issue.day, day)
                XCTAssertEqual(issue, fixed[day - 1])
                XCTAssertEqual(issue.circulation(), station.subscribers.values.reduce(0,+))
                XCTAssertEqual(issue.digitalReach() + issue.readers.reduce(0) { $0 + $1.reads - $1.digital }, issue.audience())
                XCTAssertTrue(issue.includes(nil, query: ""))
                XCTAssertTrue(issue.asText(voyage: ship.name).contains(ship.name))
                XCTAssertLessThanOrEqual(issue.audience(), 300)
            }
            let archive = PressArchive(issues: fixed)
            XCTAssertGreaterThan(archive.totalReads(), 0)
            XCTAssertNotNil(archive.costPerHundred())
            XCTAssertNotNil(archive.returnRate())
            XCTAssertNotNil(archive.busiestWriter())
            XCTAssertFalse(archive.gaps().isEmpty)
            XCTAssertTrue(archive.report(ship.name).contains("Day 14"))
            XCTAssertFalse(archive.search("bergen", beat: .port).isEmpty && route == .nordic)
            XCTAssertTrue(archive.search("xxyyzz", beat: nil).isEmpty)
            for group in PressReader.allCases {
                XCTAssertEqual(archive.flow(group).count, 14)
                XCTAssertNotNil(archive.favorite(group))
            }
        }
    }

    func testLineupProtectsLockedStoriesDuringAutomaticEditing() throws {
        let brief = PressBrief(voyage)
        var station = PressStation.initial(voyage)
        var lineup = station.lineup
        lineup.commission(.backstage, brief: brief, load: [:])
        lineup.commission(.science, brief: brief, load: [:])
        XCTAssertEqual(lineup.pitches.count, 6)
        lineup.commission(.people, brief: brief, load: [:])
        XCTAssertEqual(lineup.pitches.count, 6)
        lineup.promote(.science)
        lineup.protect(.science)
        lineup.drop(.science)
        XCTAssertEqual(lineup.pitches.first?.beat, .science)
        lineup.page = .slip
        lineup.rotate(brief, recent: [.port, .forecast], load: [:])
        XCTAssertTrue(lineup.locked.contains(.science))
        XCTAssertEqual(lineup.pitches.count, 6)
        XCTAssertLessThan(lineup.columnsLeft(), 0)
        let run = PressRun(lineup, brief: brief, load: [:], recent: [])
        let trimmed = run.reduceToFit(recent: [])
        XCTAssertLessThanOrEqual(trimmed.pitches.count, lineup.pitches.count)
        XCTAssertEqual(trimmed.pitches.first, lineup.pitches.first)
        XCTAssertTrue(run.proofs.allSatisfy { !$0.placement().isEmpty })
        lineup.protect(.science)
        lineup.drop(.science)
        XCTAssertFalse(lineup.pitches.contains { $0.id == .science })
        station.lineup = lineup
        let edition = PressEdition(station: station, brief: brief)
        XCTAssertFalse(edition.feedback(plan: station.delivery).isEmpty)
        XCTAssertGreaterThanOrEqual(edition.run.cameras, 0)
        XCTAssertLessThanOrEqual(edition.run.cameras, 2)
        XCTAssertTrue(edition.issue.readers.allSatisfy { (0...100).contains($0.servedPercent()) })
    }

    func testDistributionTrialRankingAndApplyExactlyReproducesQuote() throws {
        var station = PressStation.initial(voyage)
        let brief = PressBrief(voyage)
        let planner = PressPlanner(station: station, brief: brief)
        let papers = planner.pageTrials()
        let leads = planner.rivalLeads()
        XCTAssertEqual(leads.count, station.lineup.pitches.count)
        XCTAssertEqual(papers.count, PressPage.allCases.count)
        XCTAssertEqual(planner.untilSupply(voyage), 1)
        for objective in PressObjective.allCases {
            let options = planner.deliveryOptions(objective)
            XCTAssertEqual(options.count, 4)
            let ordered = objective.rank(options + papers + leads)
            let points = ordered.map { objective.points($0.issue) }
            XCTAssertEqual(points, points.sorted(by: >))
            for option in ordered {
                station = planner.station
                let modified = !option.changes(from: station).isEmpty
                station.apply(option)
                XCTAssertEqual(station != planner.station, modified)
                XCTAssertEqual(PressEdition(station: station, brief: brief).issue, option.issue)
                try station.validate(for: voyage)
            }
        }
    }

    func testWriterCapacityAndRealCopyForEveryBeat() throws {
        var ship = voyage
        for desk in ShipOffice.allCases { desk.commission(&ship, from: voyage) }
        let brief = PressBrief(ship)
        XCTAssertEqual(brief.sources.count, PressBeat.allCases.count)
        let station = PressStation.initial(voyage)
        var lineup = station.lineup
        let planner = PressPlanner(station: station, brief: brief)
        for topic in PressBeat.allCases {
            XCTAssertTrue(ShipOffice.allCases.contains(topic.relatedOffice()))
            XCTAssertFalse(topic.headline(brief).isEmpty)
            XCTAssertFalse(topic.copy(brief).isEmpty)
            for writer in PressWriter.allCases {
                let pitch = PressPitch(beat: topic, writer: writer, length: .feature, photo: true)
                let run = PressRun(.init(pitches: [pitch]), brief: brief, load: [writer: 6], recent: [topic])
                XCTAssertEqual(run.proofs.first?.hold, .reporter)
                XCTAssertNotNil(run.bestSubstitute(for: pitch, recent: []))
            }
        }
        let issue = PressArchive(issues: planner.forecast(ship, refresh: true))
        XCTAssertEqual(issue.issues.count, 14)
        XCTAssertEqual(lineup.camerasNeeded(), 2)
        XCTAssertGreaterThan(lineup.booked(.lee, in: brief), 0)
        lineup.extraEditor = true
        lineup.overtime = true
        lineup.check = false
        XCTAssertEqual(lineup.editorMinutes(), 240)
        var station2 = station
        station2.delivery.copies = 240
        station2.delivery.pickup = 0
        station2.delivery.digital = false
        station2.delivery.door = false
        station2.delivery.givePriority(to: .regular)
        XCTAssertEqual(station2.delivery.priority.first, .regular)
        XCTAssertEqual(station2.delivery.orderToCover(lineup, watches: 3), 600)
        let constrained = PressPlanner(station: station2, brief: brief).forecast(voyage, refresh: false)
        XCTAssertEqual(PressArchive(issues: constrained).firstPaperShortage(for: station2.delivery), 1)
        XCTAssertTrue(constrained.allSatisfy { $0.digitalReach() == 0 })
    }

    func testTamperedStockDuplicatedSlotsAndPriorityAreRejected() throws {
        var station = PressStation.initial(voyage)
        station.delivery.paper += 1
        XCTAssertThrowsError(try station.validate(for: voyage))
        station.delivery.paper -= 1
        station.delivery.priority.append(.regular)
        XCTAssertThrowsError(try station.validate(for: voyage))
        station.delivery.priority = PressReader.allCases
        let pitch = try XCTUnwrap(station.lineup.pitches.first)
        station.lineup.pitches.append(pitch)
        XCTAssertThrowsError(try station.validate(for: voyage))
        station.lineup.pitches.removeLast()
        station.lineup.locked = [.science]
        XCTAssertThrowsError(try station.validate(for: voyage))
        station.lineup.locked = []
        station.subscribers[.explorer] = Int.max
        XCTAssertThrowsError(try station.validate(for: voyage))
    }
}

