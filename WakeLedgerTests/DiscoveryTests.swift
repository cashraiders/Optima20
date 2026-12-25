import XCTest
@testable import cruiseshipmanager

final class DiscoveryTests: XCTestCase {
    private func ship(_ route: WakeRoute = .riviera, days: Int = 7) -> WakeVoyage {
        WakeVoyage.embark(name: "Discovery", route: route, days: days, seed: 414)
    }

    func testEveryPassageProjectsActualCloseAndReopensWithoutDuplicateRecords() throws {
        for route in WakeRoute.allCases {
            var voyage = ship(route, days: 14)
            voyage.galley = .initial(voyage)
            voyage.plant = .initial(voyage)
            voyage.shore = .initial(voyage)
            voyage.eco = .initial(voyage)
            voyage.survey = .initial(voyage)
            let planned = try XCTUnwrap(voyage.eco?.itinerary(voyage))
            XCTAssertEqual(planned.count, 14)
            for day in 1...14 {
                let shift = try XCTUnwrap(voyage.survey?.forecast(SurveyField(voyage)))
                let projection = voyage.forecast
                XCTAssertEqual(projection.offices.lines.first { $0.office == .eco }?.quote, planned[day - 1].quote())
                XCTAssertEqual(projection.offices.lines.first { $0.office == .survey }?.quote, shift.record.summary())
                let opening = voyage
                voyage.projectDay(projection)
                XCTAssertEqual(voyage.eco?.log.last, planned[day - 1])
                XCTAssertEqual(voyage.survey?.log.last, shift.record)
                var eco = try XCTUnwrap(voyage.eco)
                var survey = try XCTUnwrap(voyage.survey)
                eco.close(opening)
                survey.close(opening)
                XCTAssertEqual(eco, voyage.eco)
                XCTAssertEqual(survey, voyage.survey)
                let bytes = try JSONEncoder().encode(voyage)
                voyage = try JSONDecoder().decode(WakeVoyage.self, from: bytes)
                try voyage.eco?.validate(for: voyage)
                try voyage.survey?.validate(for: voyage)
            }
            XCTAssertTrue(voyage.isComplete)
            XCTAssertEqual(voyage.eco?.outcome(for: voyage).cost, 0)
            XCTAssertEqual(voyage.survey?.outcome(for: voyage).cost, 0)
        }
    }

    func testSortingAndRemakingConserveEveryKilogramEvenUnderConstraints() throws {
        let v = ship(.adriatic)
        let facts = EcoInputs(v)
        var station = EcoStation.initial(v)
        station.order.freight.pickup = .hold
        station.order.line.shifts = 0
        station.order.line.reserve = 150
        for rule in EcoSortRule.allCases {
            station.order.line.rule = rule
            for project in EcoBuild.allCases {
                station.order.line.project = project
                let shift = station.order.commission(facts, previous: nil)
                let bins = shift.work.bins
                XCTAssertEqual(shift.record.loaded(), 0)
                XCTAssertEqual(bins.reduce(0) { $0 + $1.produced }, bins.reduce(0) { $0 + $1.end + $1.remade })
                XCTAssertEqual(shift.record.recovered(), bins.reduce(0) { $0 + $1.remade })
                XCTAssertGreaterThanOrEqual(shift.work.idle(project), 0)
                for bin in bins {
                    XCTAssertTrue((0...100).contains(bin.retainedPercent()))
                    XCTAssertTrue((0...100).contains(bin.diversionPercent()))
                    XCTAssertFalse(bin.stream.improvement(bin).isEmpty)
                }
                try shift.record.verify(after: nil)
                station.order.line.promote(.fibre, bins: bins)
                XCTAssertEqual(station.order.line.sortingOrder(bins).first, .fibre)
                XCTAssertFalse(shift.constraints(station.order).isEmpty && shift.work.batches == 0)
                if let busiest = shift.busiestStream() { XCTAssertGreaterThan(busiest.end, 0) }
                station.prepareWorkshop(shift.sorted)
                station.order.line.shifts = station.order.line.requiredShifts(bins, facts: facts) ?? 4
                try station.validate(for: v)
            }
        }
    }

    func testPierOnlyReuseSupplyAndBottleLossesCarryAcrossWatches() throws {
        var v = ship()
        v.shore = .initial(v)
        v.shore?.approach.berth = .launch
        var station = EcoStation.initial(v)
        station.order.reuse.replace = 300
        let facts = EcoInputs(v)
        let preview = station.order.commission(facts, previous: nil)
        XCTAssertEqual(preview.record.bottles.received, 0)
        XCTAssertEqual(preview.landing.loaded, 0)
        XCTAssertTrue(preview.landing.advice().contains("Tender"))
        XCTAssertFalse(preview.record.bottles.shortfall(facts, plan: station.order.reuse).isEmpty)
        let reuse = station.order.reuse
        XCTAssertTrue((0...1600).contains(reuse.issueTarget(facts, available: 840)))
        XCTAssertTrue((0...300).contains(reuse.supplyOrder(preview.record.bottles, days: 6)))
        station.close(v)
        v.openNextWatch()
        station.order.reuse.collect = false
        let next = station.order.commission(EcoInputs(v), previous: preview.record)
        XCTAssertEqual(next.record.bottles.total, preview.record.bottles.total - next.record.bottles.lost)
        XCTAssertGreaterThan(next.record.bottles.lost, 0)
        XCTAssertEqual(next.record.loaded(), 0)
        try next.record.verify(after: preview.record)
    }

    func testLabKeepsOnlyEfficientOrdersAndComparesEverySupplier() throws {
        let v = ship(.nordic)
        let eco = EcoStation.initial(v)
        let lab = EcoLab(order: eco.order, facts: EcoInputs(v), previous: nil)
        let baseline = eco.order.commission(lab.facts, previous: nil).record
        XCTAssertEqual(lab.vendors().count, 12)
        XCTAssertEqual(lab.lineTrials().count, 20)
        XCTAssertEqual(lab.refillTrials().count, 10)
        for goal in EcoGoal.allCases {
            let optimized = lab.bestProject(for: goal)
            try optimized.verify(v)
            XCTAssertFalse(goal.prefers(baseline, to: optimized.commission(lab.facts, previous: nil).record))
            let trial = lab.vendors() + lab.lineTrials() + lab.refillTrials()
            let best = try XCTUnwrap(lab.efficient(trial, goal: goal).first)
            XCTAssertFalse(trial.contains { $0.dominates(best) })
            XCTAssertTrue(best.improvements(baseline).contains("USD"))
        }
    }

    func testPickupPlannerRespectsBookedCallsAndFindsResilientAlternatives() throws {
        let v = ship(.adriatic, days: 8)
        var station = EcoStation.initial(v)
        station.order.freight.toggle(1, voyage: v)
        XCTAssertFalse(station.order.freight.booked(day: 1))
        station.order.freight.toggle(1, voyage: v)
        XCTAssertTrue(station.order.freight.booked(day: 1))
        let planner = EcoHaulage(station, voyage: v)
        let last = try XCTUnwrap(planner.windows().last)
        let baseline = planner.simulate(station.order.freight)
        XCTAssertEqual(baseline.rows, station.itinerary(v))
        for goal in EcoGoal.allCases {
            let request = EcoRouteRequest(limit: 3, finalCall: true, goal: goal)
            let routes = planner.compare(request)
            XCTAssertEqual(routes.count, 3)
            let best = try XCTUnwrap(routes.first)
            XCTAssertTrue(best.terms.dates.contains(last))
            XCTAssertLessThanOrEqual(best.terms.dates.count, request.limit)
            XCTAssertFalse(routes.contains { request.prefers($0, best) })
            XCTAssertTrue(best.daysText().contains(String(last)))
            XCTAssertTrue((0...100).contains(best.loadFactor()))
            XCTAssertTrue(best.difference(baseline).contains("USD"))
            let missed = try XCTUnwrap(planner.disruption(best))
            XCTAssertFalse(best.risk(missed).isEmpty)
            if let spare = planner.spareWindow(best) { XCTAssertFalse(best.terms.dates.contains(spare)) }
        }
    }

    func testMaterialLedgerTracksMassLossCarbonAndProgress() throws {
        var v = ship(days: 14)
        var eco = EcoStation.initial(v)
        eco.order.freight.pickup = .hold
        eco.order.line.compress = false
        eco.order.line.target = 0
        eco.order.reuse.crates = false
        eco.order.reuse.issue = 0
        for _ in 1...11 { eco.close(v); v.openNextWatch() }
        eco.order.freight.pickup = .automatic
        eco.order.freight.trucks = 4
        eco.close(v)
        let history = eco.log
        let audit = EcoAudit(rows: history, standard: .advanced)
        XCTAssertTrue(eco.transferText(v).contains("Day 12"))
        XCTAssertFalse(audit.overflowDays().isEmpty)
        XCTAssertFalse(audit.recoveryWindow().isEmpty)
        XCTAssertNil(audit.seal())
        XCTAssertNotNil(audit.worstDay())
        XCTAssertNotNil(audit.dominantLoss())
        XCTAssertTrue((0...100).contains(audit.wasteRate()))
        XCTAssertTrue((0...100).contains(audit.prevented()))
        XCTAssertTrue((0...100).contains(audit.diverted()))
        XCTAssertGreaterThan(audit.intensity(), 0)
        XCTAssertGreaterThanOrEqual(audit.remainingAllowance(days: 1, passengers: 1200), 0)
        XCTAssertLessThanOrEqual(audit.longestRun(), history.count)
        XCTAssertFalse(history[0].carbon.largestSource().isEmpty)
        for key in EcoStream.allCases {
            let row = audit.balance(key)
            XCTAssertEqual(row.made - row.removed, row.stock)
        }
        let count = EcoBuild.allCases.reduce(0) { $0 + audit.projectStats($1).batches }
        XCTAssertEqual(count, history.reduce(0) { $0 + $1.batches })
    }

    func testLabAgesSpecimensAndPrioritizesExpeditedItems() throws {
        var v = ship()
        v.day = 3
        v.allocations[.entertainment]?.crew = 0
        let field = SurveyField(v)
        var bench = SurveyBench(extra: 0, peerReview: true, cutoff: 65)
        let items = [
            SurveyFind(day: 1, slot: .dawn, method: .slide, kind: .micro, quality: 90, count: 8),
            SurveyFind(day: 1, slot: .noon, method: .scope, kind: .flora, quality: 80, count: 1),
            SurveyFind(day: 2, slot: .dusk, method: .scope, kind: .drifting, quality: 96, count: 1)
        ]
        bench.expedite = items[2].id
        for queue in SurveyQueue.allCases {
            bench.queue = queue
            let review = bench.review(items, field: field, known: [])
            XCTAssertEqual(review.expired, [items[0]])
            XCTAssertEqual(review.approved, [items[2]])
            XCTAssertEqual(review.nextPriority(day: field.day), items[1])
            XCTAssertEqual(review.acceptance(), 100)
            XCTAssertEqual(bench.clearance(items, field: field), 2)
            XCTAssertEqual(items[1].grade(field.day), "Strong")
        }
    }

    func testGoalPlanningRespectsFieldConstraintsAndTracksPower() throws {
        let v = ship()
        let field = SurveyField(v)
        let kit = SurveyKit()
        var station = SurveyStation.initial(v)
        let atlas = SurveyAtlas(findings: [], route: v.route)
        for kind in SurveyKind.allCases {
            station.program.planFocus(kind, field: field)
            XCTAssertFalse(field.opportunity(kind).isEmpty)
            XCTAssertFalse(kind.guidance(v.route).isEmpty)
        }
        for goal in SurveyGoal.allCases {
            station.program.goal = goal
            station.program.addressGaps(field, atlas: atlas)
            try station.validate(for: v)
            let shift = station.forecast(field)
            XCTAssertFalse(shift.bottleneck(field).isEmpty)
            XCTAssertTrue(shift.handover(field).contains("Day 1"))
            let supply = station.program.supply
            let schedule = station.program.sessions
            XCTAssertNotNil(kit.mostWorn(schedule))
            XCTAssertLessThanOrEqual(supply.refillEstimate(kit, sessions: schedule, days: 7), 20)
            XCTAssertNotNil(supply.chargingTarget(field, gear: kit, sessions: schedule))
            XCTAssertGreaterThanOrEqual(shift.record.closing.charge, supply.reserve)
            XCTAssertGreaterThan(kit.endurance(.slide, blocks: 3, reserve: supply.reserve), 0)
            for run in shift.runs { XCTAssertFalse(run.report(v.route).isEmpty) }
        }
    }

    func testExhibitsCanPinOnlyArchivedMaterialAndTrimLastPins() throws {
        let field = SurveyField(ship())
        let items = [
            SurveyFind(day: 1, slot: .dawn, method: .slide, kind: .micro, quality: 74, count: 4),
            SurveyFind(day: 1, slot: .dusk, method: .camera, kind: .cetacean, quality: 92, count: 1)
        ]
        var gallery = SurveyGallery()
        gallery.pin(items[0])
        gallery.pin(items[1])
        XCTAssertThrowsError(try gallery.verify(available: [items[0].id]))
        gallery.resize(1)
        try gallery.verify(available: [items[0].id])
        XCTAssertEqual(gallery.curate(items, field: field, repeated: []), [items[0]])
        gallery.pin(items[0])
        for theme in SurveyTheme.allCases {
            gallery.theme = theme
            let pieces = gallery.curate(items, field: field, repeated: [])
            let target = gallery.efficientTours(pieces, field: field)
            XCTAssertTrue((1...4).contains(target))
            XCTAssertLessThan(gallery.quality(pieces, repeated: Set(items.map(\.id))), gallery.quality(pieces, repeated: []))
        }
    }

    func testAllTrialModesProduceValidOrdersWithoutChangingTheBaseline() throws {
        let v = ship(.aegean)
        let field = SurveyField(v)
        let station = SurveyStation.initial(v)
        let original = station.forecast(field).record
        for aim in SurveyAim.allCases {
            let lab = SurveyTrials(station, field: field, aim: aim)
            for section in 0...3 {
                let options = lab.ranked(section: section, slot: .dawn, budget: 9)
                XCTAssertFalse(options.isEmpty)
                XCTAssertEqual(options.map(\.score), options.map(\.score).sorted(by: >))
                for option in options {
                    try option.program.verify(lab.library)
                    XCTAssertFalse(option.delta(original).isEmpty)
                    try option.result.verify()
                }
            }
        }
        XCTAssertEqual(original, station.forecast(field).record)
    }


    func testHabitatAndArchiveSummariesUseClosedEvidenceOnly() throws {
        var v = ship(.nordic)
        var station = SurveyStation.initial(v)
        station.program.bench.cutoff = 35
        for _ in 1...6 { station.close(v); v.openNextWatch() }
        let atlas = SurveyAtlas(findings: station.library().published, route: v.route)
        let review = ExpeditionReview(log: station.log, route: v.route)
        XCTAssertNotNil(review.demandPeak())
        XCTAssertGreaterThan(review.hitRate(), 0)
        XCTAssertGreaterThan(review.longestSeries(), 0)
        XCTAssertTrue((0...100).contains(review.meanScore()))
        XCTAssertTrue(review.spendPerVisit().hasPrefix("$"))
        XCTAssertGreaterThanOrEqual(review.repeatVisits(), 0)
        let first = try XCTUnwrap(atlas.dominant())
        XCTAssertFalse(review.lastSightings(first).isEmpty)
        XCTAssertLessThanOrEqual(review.opportunityDays(first, voyage: v).count, 1)
        XCTAssertTrue((0...100).contains(atlas.diversityIndex()))
        XCTAssertFalse(atlas.days(first).isEmpty)
        XCTAssertTrue(atlas.export().contains(first.species(on: v.route)))
        XCTAssertFalse(atlas.select(first, method: nil, query: first.species(on: v.route)).isEmpty)
        for goal in SurveyGoal.allCases {
            let when = review.firstSuccess(goal, duration: 7)
            let score = goal.score(atlas, log: station.log)
            XCTAssertEqual(when != nil, score >= goal.target(days: 7))
            XCTAssertFalse(goal.progress(atlas, log: station.log, days: 7).isEmpty)
        }
        let planner = SurveyTransect(v, station: station)
        for choice in SurveyDivision.allCases {
            let a = planner.sample(choice, primary: true, verifiedOnly: true)
            let b = planner.sample(choice, primary: false, verifiedOnly: true)
            XCTAssertEqual(a.items.count + b.items.count, atlas.findings.count)
            XCTAssertTrue((0...100).contains(planner.overlap(a, b)))
            XCTAssertFalse(planner.effortBias(a, b).isEmpty)
            XCTAssertFalse(a.summary().isEmpty)
            if let key = planner.contrast(a, b) { XCTAssertNotEqual(a.rate(key), b.rate(key)) }
            if let item = planner.followUp(a, b, field: SurveyField(v)) { XCTAssertFalse(a.kinds().intersection(b.kinds()).contains(item)) }
            if let slot = a.strongestSlot() { XCTAssertTrue(a.items.contains { $0.slot == slot }) }
        }
        for row in station.log { XCTAssertEqual(row.contents(atlas.findings).count, row.shown.count) }
    }

    func testRejectsOrphanReferencesInvalidQuantitiesAndForgedTotals() throws {
        var v = ship()
        var eco = EcoStation.initial(v)
        var survey = SurveyStation.initial(v)
        survey.program.bench.expedite = Int.max
        XCTAssertThrowsError(try survey.validate(for: v))
        survey.program.bench.expedite = nil
        survey.program.sessions[0].blocks = Int.max
        XCTAssertThrowsError(try survey.validate(for: v))
        eco.order.freight.dates.insert(Int.min)
        XCTAssertThrowsError(try eco.validate(for: v))
        eco.order.freight.dates.removeAll()
        eco.close(v)
        v.openNextWatch()
        let json = String(decoding: try JSONEncoder().encode(eco), as: UTF8.self)
        let edited = json.replacingOccurrences(of: "\"start\":0", with: "\"start\":1")
        XCTAssertNotEqual(json, edited)
        let bad = try JSONDecoder().decode(EcoStation.self, from: Data(edited.utf8))
        XCTAssertThrowsError(try bad.validate(for: v))
    }
}

extension DiscoveryTests {
    func testScarceSlidesUseAnAlternateSessionOnlyWhenAuthorized() throws {
        let field = SurveyField(ship())
        let planned = SurveySession(slot: .dawn, method: .slide, target: .micro)
        var supply = SurveySupply()
        supply.alternate = false
        var kit = SurveyKit(slides: 0)
        let opening = kit
        let paused = SurveyRun.conduct(planned, field: field, gear: &kit, supply: supply)
        XCTAssertNil(paused.actual)
        XCTAssertEqual(paused.fee, 0)
        XCTAssertEqual(paused.notice, "Insufficient slides")
        XCTAssertEqual(kit, opening)
        supply.alternate = true
        let run = SurveyRun.conduct(planned, field: field, gear: &kit, supply: supply)
        let actual = try XCTUnwrap(run.actual)
        XCTAssertNotEqual(actual.method, .slide)
        XCTAssertTrue(actual.method.candidates().contains(actual.target))
        XCTAssertEqual(kit.charge, opening.charge - actual.method.drain(blocks: actual.blocks))
        XCTAssertEqual(kit.slides, 0)
        XCTAssertEqual(run.fee, actual.fee(attendees: run.attendees))
        XCTAssertTrue(run.report(field.route).contains("Switched"))
        supply.technician = actual.method
        supply.serviceAt = 100
        XCTAssertEqual(kit.maintain(supply), actual.method.wear(blocks: actual.blocks))
        XCTAssertEqual(kit.condition[actual.method], 100)
    }

    func testMidPassageStartDoesNotInventEarlyHistoryOrUnfundedMood() throws {
        var v = ship(.adriatic, days: 7)
        v.day = 6
        v.cash = v.plannedSpend
        v.eco = .initial(v)
        v.survey = .initial(v)
        try v.eco?.validate(for: v)
        try v.survey?.validate(for: v)
        let bill = v.forecast.offices
        XCTAssertEqual(bill.lines.count, 2)
        XCTAssertTrue(bill.lines.allSatisfy { $0.paid == 0 && $0.effect < 0 })
        v.projectDay(v.forecast)
        v.projectDay(v.forecast)
        XCTAssertTrue(v.isComplete)
        XCTAssertEqual(v.eco?.log.map(\.day), [6, 7])
        XCTAssertEqual(v.survey?.log.map(\.day), [6, 7])
        try v.eco?.validate(for: v)
        try v.survey?.validate(for: v)
    }

    func testUnavailablePiersBlockScheduledHandoffsAndPlannerRequiresNoFakeCall() throws {
        var v = ship(.adriatic)
        v.shore = .initial(v)
        v.shore?.approach.berth = .launch
        var eco = EcoStation.initial(v)
        eco.order.freight.pickup = .hold
        eco.order.freight.toggle(3, voyage: v)
        XCTAssertEqual(eco.order.freight.pickup, .hold)
        eco.order.freight.toggle(4, voyage: v)
        XCTAssertEqual(eco.order.freight.dates, [4])
        let planner = EcoHaulage(eco, voyage: v)
        XCTAssertEqual(planner.windows(), [])
        XCTAssertEqual(planner.calendars(limit: 1, requireLast: true), [[]])
        let outcome = planner.simulate(eco.order.freight)
        XCTAssertTrue(outcome.rows.allSatisfy { $0.loaded() == 0 })
        XCTAssertNil(planner.disruption(outcome))
        XCTAssertNil(planner.spareWindow(outcome))
        XCTAssertGreaterThan(outcome.remaining(), 0)
        var all = eco.order.freight
        all.pickup = .automatic
        XCTAssertEqual(planner.simulate(all).rows, outcome.rows)
    }

    func testPendingEvidenceCannotBePublishedTwiceOrAfterExpiry() throws {
        let slide = SurveyFind(day: 1, slot: .dawn, method: .slide, kind: .micro, quality: 85, count: 7)
        var library = SurveyLibrary(pending: [slide])
        let tooLate = SurveyDay(day: 3, finds: [], accepted: [slide.id], processed: [slide.id], shown: [], classes: 0, gallery: 0,
                                rating: 0, ran: 0, charge: 0, closing: SurveyKit())
        XCTAssertThrowsError(try library.verifyAndRecord(tooLate))
        let accepted = SurveyDay(day: 2, finds: [], accepted: [slide.id], processed: [slide.id], shown: [slide.id],
                                 classes: 0, gallery: 10, rating: 88, ran: 0, charge: 8, closing: SurveyKit())
        try library.verifyAndRecord(accepted)
        XCTAssertTrue(library.pending.isEmpty)
        XCTAssertEqual(library.published, [slide])
        XCTAssertThrowsError(try library.verifyAndRecord(accepted))
    }
}
