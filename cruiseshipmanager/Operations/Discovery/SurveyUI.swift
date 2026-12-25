import SwiftUI

struct SurveyConsole: View {
    @Binding var station: SurveyStation
    let voyage: WakeVoyage

    var body: some View {
        let field = SurveyField(voyage)
        let shift = station.forecast(field)
        List {
            overview(field, shift)
            Section("Expedition") {
                link(.field, "binoculars")
                link(.gear, "battery.75percent")
                link(.bench, "magnifyingglass")
                link(.atlas, "books.vertical")
            }
            Section("Public program") {
                link(.gallery, "photo.on.rectangle.angled")
                link(.goal, "flag")
                link(.compare, "arrow.left.arrow.right")
                link(.log, "book")
                NavigationLink { SurveyComparison(station: $station, voyage: voyage) } label: {
                    Label("Compare habitats", systemImage: "chart.bar.xaxis")
                }.accessibilityIdentifier("survey.habitats")
            }
            charges(shift, field: field)
        }.listStyle(.insetGrouped).scrollContentBackground(.hidden).background(WakeInk.paper).tint(WakeInk.orange)
    }

    private func overview(_ field: SurveyField, _ shift: SurveyShift) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("FIELD NOTES  /  DAY \(voyage.day)").font(WakeInk.instrument).foregroundStyle(WakeInk.teal)
                Text(field.atSea ? "Open water" : "Coastal watch").font(WakeInk.deckTitle)
                Text(shift.record.summary().summary)
                Text(shift.bottleneck(field)).font(.footnote).foregroundStyle(WakeInk.muted)
            }.padding(.vertical, 6)
        }.listRowBackground(WakeInk.surface)
    }

    private func link(_ page: SurveyDesk.Page, _ symbol: String) -> some View {
        NavigationLink {
            SurveyDesk(station: $station, voyage: voyage, page: page)
        } label: { Label(page.rawValue, systemImage: symbol) }
            .accessibilityIdentifier("survey." + String(describing: page))
    }

    private func charges(_ shift: SurveyShift, field: SurveyField) -> some View {
        Section("Today’s quote · $180 cap") {
            PlantReading("Equipment", value: "$\(shift.equipment)")
            PlantReading("Sessions", value: "$\(shift.runs.reduce(0) { $0 + $1.fee })")
            PlantReading("Review", value: "$\(station.program.bench.price())")
            PlantReading("Exhibition", value: "$\(station.program.gallery.quote(shift.pieces))")
            ShareLink(item: shift.handover(field)) { Label("Share simulated forecast", systemImage: "square.and.arrow.up") }
        }
    }
}

private struct SurveyDesk: View {
    enum Page: String {
        case field = "Field sessions", gear = "Gear locker", bench = "Review bench", atlas = "Field atlas"
        case gallery = "Exhibition", goal = "Expedition badges", compare = "Trial orders", log = "Discovery log"
    }
    @Binding var station: SurveyStation
    let voyage: WakeVoyage
    let page: Page
    @State private var slot = SurveySlot.dawn
    @State private var selected = SurveyKind.cetacean
    @State private var search = ""
    @State private var tool: SurveyMethod?
    @State private var filter: SurveyKind?
    @State private var aim = SurveyAim.new
    @State private var mode = 0
    @State private var effort = 9
    @State private var message: String?

    var body: some View {
        let field = SurveyField(voyage)
        let library = station.library()
        let shift = station.forecast(field)
        let atlas = SurveyAtlas(findings: library.published, route: voyage.route)
        let review = ExpeditionReview(log: station.log, route: voyage.route)
        List {
            switch page {
            case .field: schedule(field, shift: shift)
            case .gear: tools(field, gear: station.log.last?.closing ?? SurveyKit(), shift: shift)
            case .bench: bench(field, library, shift)
            case .atlas: catalog(field, atlas, review)
            case .gallery: gallery(field, library, shift)
            case .goal: goals(field, atlas, review)
            case .compare: compare(field, shift)
            case .log: journal(review, atlas)
            }
        }.plantDeskStyle(page.rawValue)
    }

    private func chooseSlot() -> some View {
        Picker("Session", selection: $slot) {
            ForEach(SurveySlot.allCases) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented)
    }

    private func selection(_ field: SurveyField) -> Binding<SurveyMethod> {
        let index = slot.number
        return Binding(get: { station.program.sessions[index].method },
                       set: { station.program.sessions[index].switchTool($0, field: field) })
    }

    @ViewBuilder private func schedule(_ field: SurveyField, shift: SurveyShift) -> some View {
        let item = station.program.sessions[slot.number]
        Section("Deck conditions · \(field.air.outlook())") {
            Text("Wind \(field.air.wind) kn · Visibility \(field.air.visibility) km · Ship \(field.speed) kn")
            chooseSlot()
            Picker("Protocol", selection: selection(field)) { ForEach(SurveyMethod.allCases) { Text($0.rawValue).tag($0) } }
            Picker("Focus", selection: $station.program.sessions[slot.number].target) {
                ForEach(item.method.candidates()) { Text($0.species(on: field.route)).tag($0) }
            }
            Stepper("\(item.blocks * 15) min", value: $station.program.sessions[slot.number].blocks, in: 0...6)
            Toggle("Guest naturalist", isOn: $station.program.sessions[slot.number].hosted)
            Text("Set zero minutes to pause. Daylight \(slot.light(field))%. \(item.target.guidance(field.route))").font(.footnote)
        }
        sessionResults(shift, field)
        Section("Simulated field guide") {
            ForEach(SurveyKind.allCases) { kind in speciesPlan(kind, field) }
        }
    }

    private func sessionResults(_ shift: SurveyShift, _ field: SurveyField) -> some View {
        Section("Projected sessions") {
            ForEach(shift.runs) { run in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(run.id.rawValue) · \(run.attendees) guests · \(run.threshold)% detection").font(.headline)
                    Text(run.report(field.route)).font(.footnote)
                }
            }
        }
    }

    private func speciesPlan(_ kind: SurveyKind, _ field: SurveyField) -> some View {
        Button {
            station.program.planFocus(kind, field: field)
            if let best = field.bestSlot(for: kind) { slot = best }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Plan \(kind.species(on: field.route))")
                Text(field.opportunity(kind)).foregroundStyle(WakeInk.muted).font(.footnote)
            }
        }.disabled(field.bestSlot(for: kind) == nil)
    }

    @ViewBuilder private func tools(_ field: SurveyField, gear: SurveyKit, shift: SurveyShift) -> some View {
        let supply = station.program.supply
        let sessions = station.program.sessions
        Section("Before fieldwork") {
            Stepper("Charge \(supply.charging) units", value: $station.program.supply.charging, in: 0...100, step: 10)
            Stepper("Reserve \(supply.reserve)", value: $station.program.supply.reserve, in: 0...50, step: 5)
            if let target = supply.chargingTarget(field, gear: gear, sessions: sessions) {
                Button("Match planned load · \(target)") { station.program.supply.charging = target }
            } else { Text("Planned load exceeds battery capacity. Shorten a session.").foregroundStyle(WakeInk.orange) }
            PlantReading("Opening / closing", value: "\(gear.charge) / \(shift.record.closing.charge)")
            Toggle("Replace blocked field sessions", isOn: $station.program.supply.alternate)
        }
        supplies(gear, sessions, field)
        maintenance(gear)
        condition(shift.record.closing, reserve: supply.reserve)
    }

    private func supplies(_ gear: SurveyKit, _ sessions: [SurveySession], _ field: SurveyField) -> some View {
        Section("Microscope slides") {
            PlantReading("Opening", value: "\(gear.slides) of 36")
            Stepper("Deliver \(station.program.supply.slides) per pier", value: $station.program.supply.slides, in: 0...20)
            let count = station.program.supply.refillEstimate(gear, sessions: sessions, days: voyage.days - voyage.day + 1)
            Button("Cover remaining sessions · up to \(count)") { station.program.supply.slides = count }
            Text(field.pier ? "Supplies available today. Orders repeat at each pier." : "Next delivery requires a pier.").font(.footnote)
        }
    }

    private func maintenance(_ gear: SurveyKit) -> some View {
        Section("Maintenance before use") {
            Picker("Service", selection: $station.program.supply.technician) {
                Text("None").tag(SurveyMethod?.none)
                ForEach(SurveyMethod.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }
            Stepper("Repair at \(station.program.supply.serviceAt)% or less", value: $station.program.supply.serviceAt, in: 0...100, step: 10)
            if let worn = gear.mostWorn(station.program.sessions) {
                Button("Prioritize most worn · \(worn.rawValue)") { station.program.supply.technician = worn }
            }
        }
    }

    private func condition(_ gear: SurveyKit, reserve: Int) -> some View {
        Section("After close · 45 min sessions left") {
            ForEach(SurveyMethod.allCases) { method in
                PlantReading(method.rawValue, value: "\(gear.condition[method] ?? 0)% · \(gear.endurance(method, blocks: 3, reserve: reserve)) runs")
            }
            Text("Each estimate assumes exclusive battery use with no deliveries or servicing.").font(.footnote)
        }
    }

    @ViewBuilder private func bench(_ field: SurveyField, _ library: SurveyLibrary, _ shift: SurveyShift) -> some View {
        let plan = station.program.bench
        Section("Selection policy") {
            Picker("Queue", selection: $station.program.bench.queue) { ForEach(SurveyQueue.allCases, id: \.self) { Text($0.rawValue) } }
            Toggle("Peer review", isOn: $station.program.bench.peerReview)
            Stepper("Minimum \(plan.cutoff)/100", value: $station.program.bench.cutoff, in: 35...90, step: 5)
            Stepper("\(plan.extra) extra half-hours", value: $station.program.bench.extra, in: 0...3)
            PlantReading("Minutes used", value: "\(shift.review.spent) / \(plan.minutes(field))")
            if let count = plan.clearance(library.pending + shift.record.finds, field: field) {
                Button("Fit all records · \(count) extra") { station.program.bench.extra = count }
            }
        }
        pending(library.pending, plan: plan)
        reviewStats(shift.review, field: field)
    }

    @ViewBuilder private func pending(_ queue: [SurveyFind], plan: SurveyBench) -> some View {
        if !queue.isEmpty {
            Section("Review first · one watch") {
                Picker("Priority", selection: $station.program.bench.expedite) {
                    Text("No override").tag(Int?.none)
                    ForEach(queue) { Text($0.label(voyage.route)).tag(Optional($0.id)) }
                }
                ForEach(queue) { item in
                    PlantReading("#\(item.id) · \(item.grade(voyage.day))", value: "\(plan.duration(item)) min")
                }
            }
        }
    }

    private func reviewStats(_ review: SurveyReview, field: SurveyField) -> some View {
        Section("Projected decisions · \(review.acceptance())% approved") {
            PlantReading("Approved / declined", value: "\(review.approved.count) / \(review.declined.count)")
            PlantReading("Waiting / expired", value: "\(review.waiting.count) / \(review.expired.count)")
            if let priority = review.nextPriority(day: field.day) { Text("Next waiting item · \(priority.label(field.route))") }
            Text("Slides expire after one extra day, scope footage after two, other recordings after three. Peer review adds nine points and takes 12 extra minutes.").font(.footnote)
        }
    }

    @ViewBuilder private func catalog(_ field: SurveyField, _ atlas: SurveyAtlas, _ review: ExpeditionReview) -> some View {
        Section("Approved after close") {
            PlantReading("Groups", value: "\(atlas.richness()) / 6")
            PlantReading("Diversity index", value: "\(atlas.diversityIndex()) / 100")
            if let dominant = atlas.dominant() { Text("Most sightings · \(dominant.species(on: field.route))") }
            if !atlas.findings.isEmpty {
                ShareLink(item: atlas.export()) { Label("Share field notes", systemImage: "square.and.arrow.up") }
            }
        }
        speciesCard(field, atlas, review)
        filters()
        let results = atlas.select(filter, method: tool, query: search)
        Section("Results · \(results.count)") {
            if results.isEmpty { Text("No matching approved records yet.") }
            ForEach(results) { item in finding(item) }
        }
    }

    private func filters() -> some View {
        Section("Search archive") {
            TextField("Species, ticket or day", text: $search)
            Picker("Group", selection: $filter) {
                Text("All").tag(SurveyKind?.none)
                ForEach(SurveyKind.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }
            Picker("Protocol", selection: $tool) {
                Text("All").tag(SurveyMethod?.none)
                ForEach(SurveyMethod.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }
        }
    }

    private func speciesCard(_ field: SurveyField, _ atlas: SurveyAtlas, _ review: ExpeditionReview) -> some View {
        Section("Observation planner") {
            Picker("Group", selection: $selected) { ForEach(SurveyKind.allCases) { Text($0.rawValue).tag($0) } }
            PlantReading("Observed / days", value: "\(atlas.total(selected)) / \(atlas.days(selected).count)")
            if let best = atlas.best(selected) { Text("Best · \(best.label(field.route))") }
            if let recent = review.lastSightings(selected).first { Text("Last seen on day \(recent.day), including unreviewed records.") }
            let dates = review.opportunityDays(selected, voyage: voyage)
            Text(dates.isEmpty ? "No high-scoring slots ahead." : "Promising days · " + dates.map(String.init).joined(separator: ", "))
            speciesPlan(selected, field)
        }
    }

    private func finding(_ item: SurveyFind) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.label(voyage.route)).font(.headline)
            Text("\(item.method.rawValue) · \(item.count) sightings · \(item.quality)/100").font(.footnote)
        }
    }

    @ViewBuilder private func gallery(_ field: SurveyField, _ library: SurveyLibrary, _ shift: SurveyShift) -> some View {
        let plan = station.program.gallery
        Section("Curate tonight’s show") {
            Picker("Theme", selection: $station.program.gallery.theme) { ForEach(SurveyTheme.allCases, id: \.self) { Text($0.rawValue) } }
            Stepper("\(plan.panels) panels", value: Binding(get: { plan.panels }, set: { station.program.gallery.resize($0) }), in: 1...6)
            Stepper("\(plan.tours) tours", value: $station.program.gallery.tours, in: 0...4)
            Toggle("Interpretive labels", isOn: $station.program.gallery.labels)
            let count = plan.efficientTours(shift.pieces, field: field)
            Button("Match attendance · \(count) tours") { station.program.gallery.tours = count }
        }
        Section("Projection · \(shift.record.gallery) guests · \(shift.record.rating)/100") {
            if shift.pieces.isEmpty { Text("No exhibits available. Review today’s findings first.") }
            ForEach(shift.pieces) { finding($0) }
        }
        pinboard(library, plan)
    }

    private func pinboard(_ library: SurveyLibrary, _ plan: SurveyGallery) -> some View {
        Section("Reserve panels for archived records") {
            Text("Pins persist. Reducing panel count releases the last pins first. Consecutive repeats reduce ratings.").font(.footnote)
            ForEach(library.published) { item in
                let pinned = plan.pins.contains(item.id)
                Button { station.program.gallery.pin(item) } label: {
                    Label(item.label(voyage.route), systemImage: pinned ? "pin.fill" : "pin")
                }.disabled(!pinned && plan.pins.count == plan.panels)
            }
        }
    }

    @ViewBuilder private func goals(_ field: SurveyField, _ atlas: SurveyAtlas, _ review: ExpeditionReview) -> some View {
        let goal = station.program.goal
        let days = voyage.days - station.entered + 1
        Section("Active mission") {
            Picker("Focus", selection: $station.program.goal) { ForEach(SurveyGoal.allCases, id: \.self) { Text($0.rawValue) } }
            Text(goal.progress(atlas, log: station.log, days: days))
            let wanted = goal.candidates(atlas)
            if !wanted.isEmpty {
                Button("Plan available mission targets") {
                    station.program.addressGaps(field, atlas: atlas)
                    message = station.program.sessions.map { $0.target.species(on: field.route) }.joined(separator: " · ")
                }
                if let message { Text(message).font(.footnote) }
                ForEach(wanted) { speciesPlan($0, field) }
            }
        }
        Section("Badges from closed watches") {
            ForEach(SurveyGoal.allCases, id: \.self) { key in
                let day = review.firstSuccess(key, duration: days)
                VStack(alignment: .leading, spacing: 5) {
                    Label(key.rawValue, systemImage: day == nil ? "circle" : "seal.fill")
                    Text(key.progress(atlas, log: station.log, days: days)).font(.footnote)
                    if let day { Text("Day \(day)").foregroundStyle(WakeInk.teal) }
                }
            }
        }
    }

    @ViewBuilder private func compare(_ field: SurveyField, _ shift: SurveyShift) -> some View {
        let trials = SurveyTrials(station, field: field, aim: aim)
        Section("Rank by simulated outcome") {
            Picker("Aim", selection: $aim) { ForEach(SurveyAim.allCases, id: \.self) { Text($0.rawValue) } }
            Picker("Compare", selection: $mode) {
                Text("Field").tag(0)
                Text("Review").tag(1)
                Text("Show").tag(2)
                Text("Time").tag(3)
            }
            if mode == 0 { chooseSlot() }
            if mode == 3 { Stepper("Split \(effort * 15) min", value: $effort, in: 3...18) }
            if let message { Text(message).foregroundStyle(WakeInk.teal) }
        }
        ForEach(trials.ranked(section: mode, slot: slot, budget: effort)) { trial in comparison(trial, shift.record) }
    }

    private func comparison(_ trial: SurveyTrial, _ row: SurveyDay) -> some View {
        Button {
            station.program = trial.program
            message = "Applied \(trial.id)."
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(trial.id).font(.headline)
                Text("\(trial.score) pt · \(trial.result.accepted.count) approvals · $\(trial.result.charge)")
                Text(trial.delta(row)).foregroundStyle(WakeInk.muted)
            }.font(.footnote)
        }
    }

    @ViewBuilder private func journal(_ review: ExpeditionReview, _ atlas: SurveyAtlas) -> some View {
        if station.log.isEmpty { Text("Close a watch to start your discovery log.") }
        else {
            Section("Closed watches") {
                PlantReading("Visits / price per visit", value: "\(review.totalVisits()) / \(review.spendPerVisit())")
                PlantReading("Show rating / repeats", value: "\(review.meanScore()) / \(review.repeatVisits())")
                PlantReading("Hit rate", value: "\(review.hitRate())%")
                PlantReading("Consecutive days with finds", value: "\(review.longestSeries())")
                if let day = review.demandPeak() { Text("Most visits on day \(day.day)") }
            }
            ForEach(station.log.reversed()) { row in
                DisclosureGroup("Day \(row.day) · \(row.headline())") {
                    Text(row.summary().summary)
                    Text("Exhibits").font(.headline)
                    ForEach(row.contents(atlas.findings)) { finding($0) }
                }
            }
        }
    }
}

private struct SurveyComparison: View {
    @Binding var station: SurveyStation
    let voyage: WakeVoyage
    @State private var division = SurveyDivision.route
    @State private var approved = true
    @State private var notice: String?

    var body: some View {
        let planner = SurveyTransect(voyage, station: station)
        let a = planner.sample(division, primary: true, verifiedOnly: approved)
        let b = planner.sample(division, primary: false, verifiedOnly: approved)
        List {
            Section("Closed watches") {
                Picker("Split", selection: $division) { ForEach(SurveyDivision.allCases, id: \.self) { Text($0.rawValue) } }
                Toggle("Approved finds only", isOn: $approved)
                Text(planner.effortBias(a, b)).font(.footnote)
            }
            band(a, title: "A")
            band(b, title: "B")
            contrast(planner, a, b)
            revisit(planner, a, b)
        }.plantDeskStyle("Compare habitats")
    }

    private func band(_ sample: SurveyBand, title: String) -> some View {
        Section("Group \(title)") {
            Text(sample.summary())
            if let slot = sample.strongestSlot() { Text("Most finds at \(slot.rawValue.lowercased())") }
        }
    }

    @ViewBuilder private func contrast(_ planner: SurveyTransect, _ a: SurveyBand, _ b: SurveyBand) -> some View {
        if a.sessions() > 0 && b.sessions() > 0 {
            Section("Hit rate by group · A / B") {
                ForEach(SurveyKind.allCases) { kind in
                    PlantReading(kind.rawValue, value: "\(a.rate(kind))% / \(b.rate(kind))%")
                }
                PlantReading("Species overlap", value: "\(planner.overlap(a, b))%")
                if let kind = planner.contrast(a, b) { Text("Largest gap · \(kind.species(on: voyage.route))") }
                Text("Each find counts once per field session, regardless of flock size.").font(.footnote)
            }
        }
    }

    @ViewBuilder private func revisit(_ planner: SurveyTransect, _ a: SurveyBand, _ b: SurveyBand) -> some View {
        let field = SurveyField(voyage)
        if let key = planner.followUp(a, b, field: field) {
            Section("Seen in one group only") {
                Button("Revisit \(key.species(on: voyage.route))") {
                    station.program.planFocus(key, field: field)
                    notice = "Added \(key.species(on: field.route)) · \(field.opportunity(key))"
                }
                if let notice { Text(notice).foregroundStyle(WakeInk.teal) }
            }
        }
    }
}
