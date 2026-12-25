import XCTest
@testable import cruiseshipmanager

final class WatchOperationsTests: XCTestCase {
    private func sailing(route: WakeRoute = .riviera, seed: UInt64 = 414) -> WakeVoyage {
        WakeVoyage.embark(name: "Trial", route: route, days: 7, seed: seed)
    }

    func testSchedulesConservePassengersAndRespectReleaseOrder() throws {
        for route in WakeRoute.allCases {
            for seed in 0...8 {
                var voyage = sailing(route: route, seed: UInt64(seed))
                var station = ShoreStation.initial(voyage)
                for day in 1...7 {
                    voyage.day = day
                    let call = PortAlmanac(voyage, delay: station.delay)
                    station.approach.berth = DockChoice.allCases[(day + seed) % 3]
                    station.manifest.arrange(ExcursionPolicy.allCases[day % 4], call: call, plan: station.approach)
                    let result = station.simulate(voyage)
                    let gate = PierDispatch(call: call, plan: station.approach)
                    let peak = gate.peakAshore(result.groups)
                    let counts = gate.account(at: peak.minute, parties: result.groups)
                    XCTAssertEqual(counts.away, peak.guests)
                    XCTAssertEqual(counts.away + counts.waiting + counts.returned, result.record.served)
                    XCTAssertLessThanOrEqual(result.record.served, result.record.booked)
                    XCTAssertEqual(result.groups.map(\.outbound), result.groups.map(\.outbound).sorted())
                    XCTAssertEqual(Set(result.groups.map(\.id)).count, result.groups.count)
                    XCTAssertTrue(result.groups.allSatisfy { $0.inbound > $0.outbound && $0.size <= $0.tour.groupLimit })
                    XCTAssertEqual(gate.account(at: 3000, parties: result.groups).returned, result.record.served)
                    XCTAssertEqual(station.outcome(for: voyage).cost, result.record.bill)
                    station.close(voyage)
                    XCTAssertEqual(station.calls.last, result.record)
                    XCTAssertEqual(station.delay, result.spillover())
                    if day == voyage.days { voyage.isComplete = true } else { voyage.day += 1 }
                    try station.validate(for: voyage)
                }
            }
        }
    }

    func testBerthComparisonAndPrioritySearchPreserveSettings() throws {
        let voyage = sailing()
        var station = ShoreStation.initial(voyage)
        for goal in HarborAim.allCases {
            let ranking = station.comparisons(voyage, orderedBy: goal)
            XCTAssertEqual(Set(ranking.map(\.id)).count, 9)
            XCTAssertEqual(ranking.first { $0.option == station.approach }?.score, station.simulate(voyage).record)
            for pair in zip(ranking, ranking.dropFirst()) { XCTAssertFalse(pair.1.beats(pair.0, goal: goal)) }
        }
        station.manifest.promote(.ridge)
        let before = station.simulate(voyage)
        station.optimizeQueue(voyage)
        let after = station.simulate(voyage)
        XCTAssertGreaterThanOrEqual(after.record.rating, before.record.rating)
        XCTAssertEqual(before.manifest.orders.sorted { $0.tour.rawValue < $1.tour.rawValue },
                       after.manifest.orders.sorted { $0.tour.rawValue < $1.tour.rawValue })
        XCTAssertEqual(station.itinerary(voyage).first, after.record)
        XCTAssertEqual(station.itinerary(voyage).last?.port, voyage.route.destination)
        station.manifest.orders.removeLast()
        XCTAssertThrowsError(try station.validate(for: voyage))
        station = .initial(voyage)
        station.approach.boats = 0
        XCTAssertThrowsError(try station.validate(for: voyage))
    }

    func testNoSeatNoGateAndClosedTrailAreSafe() {
        var voyage = sailing(route: .nordic)
        for seed in 1...200 {
            voyage.scenarioSeed = UInt64(seed)
            let call = PortAlmanac(voyage, delay: 0)
            if call.weather.swell < 20 { continue }
            var station = ShoreStation.initial(voyage)
            station.approach.berth = .launch
            let result = station.simulate(voyage)
            XCTAssertTrue(result.groups.isEmpty)
            XCTAssertNotNil(station.manifest.orders.first?.qualify(call, plan: station.approach))
            XCTAssertTrue(call.advice(for: station.approach).contains("suspended"))
            XCTAssertEqual(result.guestImpact(), -4)
            return
        }
        XCTFail("No rough water in the seeded range")
    }

    func testShiftAssignmentsRespectCapacityInAllPatterns() throws {
        var voyage = sailing()
        var station = RosterStation.initial(voyage)
        for preset in WakeServicePreset.allCases {
            voyage.allocations = preset.allocations
            for pattern in ServicePattern.allCases {
                station.pattern = pattern
                for aim in CrewAim.allCases {
                    station.aim = aim
                    let board = station.board(voyage)
                    let shifts = board.lines.compactMap(\.slot)
                    XCTAssertEqual(shifts.count, voyage.allocatedCrew)
                    XCTAssertEqual(Set(shifts).count, shifts.count)
                    XCTAssertEqual(Set(board.lines.map(\.id)), Set(0..<28))
                    for job in WakeDepartment.allCases {
                        XCTAssertEqual(shifts.filter { $0.station == job }.count, voyage.allocation(for: job).crew)
                        let divisions = DutyPeriod.allCases.map { board.byShift($0, task: job).count }
                        XCTAssertEqual(divisions, pattern.split(voyage.allocation(for: job).crew, for: job))
                    }
                    let mentors = board.lines.compactMap(\.coachedBy)
                    XCTAssertEqual(Set(mentors).count, mentors.count)
                    XCTAssertTrue(board.lines.allSatisfy { $0.slot == nil || $0.course == nil })
                    XCTAssertEqual(board.closeout().outcome(), station.outcome(for: voyage))
                }
            }
        }
        voyage.allocations = voyage.allocations.mapValues { _ in WakeAllocation(crew: 0, budget: 0) }
        XCTAssertEqual(station.board(voyage).staffingQuality(), 0)
        XCTAssertEqual(station.board(voyage).personnel(.off, query: "", station: nil).count, 26)
    }

    func testRectangularMatchingFindsBestSeatCombination() {
        let people = Array(RosterStation.initial(sailing()).crew.prefix(5))
        let tasks = [DutySlot(station: .cabins, period: .late, level: 0),
                     DutySlot(station: .dining, period: .dawn, level: 1),
                     DutySlot(station: .entertainment, period: .swing, level: 0)]
        let preferences = [0: DutyRequest(rest: true), 1: DutyRequest(trade: .cabins)]
        for aim in CrewAim.allCases {
            let result = DutyMatcher.fill(slots: tasks, crew: people, aim: aim, requests: preferences)
            let achieved = result.reduce(0) { $0 + people[$1.key].suitability($1.value, aim: aim, desired: preferences[$1.key]) }
            var best = Int.min
            for a in 0..<5 {
                for b in 0..<5 where b != a {
                    for c in 0..<5 where c != b && c != a {
                        let amount = zip([a,b,c], tasks).reduce(0) { running, item in
                            running + people[item.0].suitability(item.1, aim: aim, desired: preferences[item.0])
                        }
                        best = max(best, amount)
                    }
                }
            }
            XCTAssertEqual(achieved, best)
        }
    }

    func testTrainingReliefRequestsAndFatigueCarryToNextDay() throws {
        var voyage = sailing()
        var station = RosterStation.initial(voyage)
        station.crew[5].fatigue = 17
        XCTAssertEqual(station.protectRest(voyage), 1)
        let topic = station.recommendCourse(voyage)
        XCTAssertEqual(station.offerTuition(voyage, task: topic), 2)
        let board = station.board(voyage)
        XCTAssertNil(board.lines[5].slot)
        XCTAssertLessThan(board.lines[5].final.fatigue, 17)
        XCTAssertEqual(board.lines.filter { $0.course != nil }.count, 2)
        XCTAssertGreaterThanOrEqual(board.trainingDelta(topic), 2)
        XCTAssertEqual(board.personnel(.all, query: "rina", station: nil).first?.id, 0)
        XCTAssertEqual(station.forecast(voyage).first, board.closeout())
        let trials = RotationComparison.evaluate(station, voyage: voyage)
        XCTAssertEqual(trials.count, CrewAim.allCases.count)
        XCTAssertTrue(trials.allSatisfy { $0.days.count == voyage.days && (0...100).contains($0.average(\.quality)) })
        station.close(voyage)
        voyage.day = 2
        try station.validate(for: voyage)
        XCTAssertEqual(station.crew, board.lines.map(\.final))
        XCTAssertTrue(station.requests.isEmpty)
        let next = station.board(voyage)
        let current = next.lines[0]
        let alternative = try XCTUnwrap(station.possibleSwaps(for: current, board: next).first)
        station.exchange(current, alternative)
        let changed = station.board(voyage)
        XCTAssertEqual(changed.lines[current.id].slot?.station, alternative.slot?.station)
        XCTAssertEqual(changed.lines[alternative.id].slot?.period, current.slot?.period)
        station.requests[Int.max] = DutyRequest(rest: true)
        XCTAssertThrowsError(try station.validate(for: voyage))
    }
}
