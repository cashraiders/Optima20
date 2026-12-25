import SwiftUI

struct EcoConsole: View {
    @Binding var station: EcoStation
    let voyage: WakeVoyage

    var body: some View {
        let facts = EcoInputs(voyage)
        let shift = station.order.commission(facts, previous: station.log.last)
        List {
            header(shift)
            Section("On board") {
                link(.refill, "waterbottle")
                link(.sort, "arrow.triangle.2.circlepath")
                link(.workshop, "hammer")
                link(.freight, "truck.box")
            }
            Section("Planning") {
                link(.carbon, "leaf")
                link(.audit, "seal")
                link(.lab, "slider.horizontal.3")
                NavigationLink { EcoRoutePlanner(station: $station, voyage: voyage) } label: {
                    Label("Haulage planner", systemImage: "calendar.badge.clock")
                }.accessibilityIdentifier("eco.route")
                link(.log, "book")
            }
            expenses(shift)
        }.listStyle(.insetGrouped).scrollContentBackground(.hidden).background(WakeInk.paper).tint(WakeInk.orange)
    }

    private func header(_ shift: EcoShift) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 9) {
                Text("MATERIAL WATCH  /  DAY \(voyage.day)").font(WakeInk.instrument).foregroundStyle(WakeInk.teal)
                Text("\(shift.record.volume()) L in the hold").font(WakeInk.headline)
                ProgressView(value: Double(min(shift.record.volume(), EcoRecord.storage)), total: Double(EcoRecord.storage)).tint(WakeInk.teal)
                Text("\(EcoRecord.storage) L capacity · \(shift.record.recovered()) kg recovered")
                if let bin = shift.busiestStream() { Text("Most space · \(bin.stream.rawValue)") }
                ForEach(shift.constraints(station.order), id: \.self) { Text($0).foregroundStyle(WakeInk.orange) }
            }.font(.footnote).padding(.vertical, 4)
        }.listRowBackground(WakeInk.surface)
    }

    private func link(_ page: EcoDesk.Page, _ symbol: String) -> some View {
        NavigationLink {
            EcoDesk(station: $station, voyage: voyage, page: page)
        } label: { Label(page.rawValue, systemImage: symbol) }
            .accessibilityIdentifier("eco." + String(describing: page))
    }

    private func expenses(_ shift: EcoShift) -> some View {
        Section("Today’s quote · $180 cap") {
            PlantReading("Bottle service", value: "$\(shift.record.bottles.expense(station.order.reuse))")
            PlantReading("Processing", value: "$\(station.order.line.expense(shift.work))")
            PlantReading("Haulage", value: "$\(shift.landing.expense())")
        }
    }
}

private struct EcoDesk: View {
    enum Page: String {
        case refill = "Refill service", sort = "Sorting line", workshop = "Circular workshop", freight = "Pier transfer"
        case carbon = "Carbon budget", audit = "Passage seal", lab = "Compare orders", log = "Material ledger"
    }
    @Binding var station: EcoStation
    let voyage: WakeVoyage
    let page: Page
    @State private var goal = EcoGoal.low
    @State private var segment = 0
    @State private var message: String?
    @State private var projected: [EcoRecord] = []
    @State private var filtered = true
    @State private var focus = EcoStream.packaging

    var body: some View {
        let facts = EcoInputs(voyage)
        let shift = station.order.commission(facts, previous: station.log.last)
        List {
            switch page {
            case .refill: refill(facts, shift.record.bottles)
            case .sort: sorting(facts, shift)
            case .workshop: workshop(shift)
            case .freight: transfer(facts, shift)
            case .carbon: carbon(shift.record)
            case .audit: audit()
            case .lab: compare(EcoLab(order: station.order, facts: facts, previous: station.log.last), shift.record)
            case .log: journal()
            }
        }.plantDeskStyle(page.rawValue)
            .task(id: station) {
                guard page == .audit || page == .freight else { return }
                let candidate = station, baseline = voyage
                let result = await Task.detached(priority: .userInitiated) { candidate.itinerary(baseline) }.value
                if !Task.isCancelled { projected = result }
            }
    }

    @ViewBuilder private func refill(_ facts: EcoInputs, _ run: EcoBottleRun) -> some View {
        Section("Daily loan limit") {
            Stepper("\(station.order.reuse.issue) bottles", value: $station.order.reuse.issue, in: 0...1600, step: 100)
            Toggle("Cabin pickup", isOn: $station.order.reuse.collect)
            Button("Match refill demand") {
                station.order.reuse.issue = station.order.reuse.issueTarget(facts, available: run.clean + run.issued)
            }.accessibilityIdentifier("eco.match")
            Text(run.shortfall(facts, plan: station.order.reuse)).font(.footnote)
        }
        bottleCount(run)
        Section("Supply") {
            Toggle("Return crates", isOn: $station.order.reuse.crates)
            Toggle("Fountain drinks", isOn: $station.order.reuse.fountain)
            Stepper("Order \(station.order.reuse.replace) per pier", value: $station.order.reuse.replace, in: 0...300, step: 50)
            Button("Cover expected losses") { station.order.reuse.replace = station.order.reuse.supplyOrder(run, days: voyage.days - voyage.day + 1) }
            Text("Loans return next watch. Cabin pickup increases returns. Orders fill up to 1,800 bottles.").font(.footnote)
        }
    }

    private func bottleCount(_ run: EcoBottleRun) -> some View {
        Section("Projected bottle balance") {
            PlantReading("Brought forward", value: "\(station.log.last?.bottles.total ?? 850)")
            PlantReading("Lost / delivered", value: "\(run.lost) / \(run.received)")
            PlantReading("Washed / waiting", value: "\(run.washed) / \(run.dirty)")
            PlantReading("Clean / loaned", value: "\(run.clean) / \(run.issued)")
            PlantReading("Ship inventory", value: "\(run.total)")
        }
    }

    @ViewBuilder private func sorting(_ facts: EcoInputs, _ shift: EcoShift) -> some View {
        let line = station.order.line
        Section("Labor") {
            Picker("Sequence", selection: $station.order.line.rule) {
                ForEach(EcoSortRule.allCases, id: \.self) { Text($0.rawValue) }
            }
            Stepper("\(line.shifts) extra shifts", value: $station.order.line.shifts, in: 0...4)
            Toggle("Bale dry goods", isOn: $station.order.line.compress)
            if let count = line.requiredShifts(shift.work.bins, facts: facts) {
                Button("Cover all work · \(count) shifts") { station.order.line.shifts = count }
            } else { Text("Full processing exceeds shift capacity.").foregroundStyle(WakeInk.orange) }
            Text("\(shift.work.sorting) of \(shift.work.minutes) minutes spent sorting. Unsorted loads enter mixed waste.")
        }
        sequence(line, shift.work.bins)
        materials(shift.work.bins)
    }

    private func sequence(_ line: EcoLine, _ bins: [EcoFlow]) -> some View {
        Section("Tap to move first") {
            ForEach(line.sortingOrder(bins)) { key in
                Button { station.order.line.promote(key, bins: bins) } label: {
                    PlantReading(key.rawValue, value: "\(key.handlingTime(bins.first { $0.stream == key }?.produced ?? 0)) min")
                }
            }
        }
    }

    private func materials(_ bins: [EcoFlow]) -> some View {
        Section("Stream inspection · kg") {
            Picker("Material", selection: $focus) { ForEach(EcoStream.allCases) { Text($0.rawValue).tag($0) } }
            if let flow = bins.first(where: { $0.stream == focus }) {
                PlantReading("Carried / new", value: "\(flow.start) / \(flow.produced)")
                PlantReading("Prevented", value: "\(flow.avoided)")
                PlantReading("Mixed in / out", value: "\(flow.blended) / \(flow.rejects)")
                PlantReading("Remade / sent", value: "\(flow.remade) / \(flow.loaded)")
                PlantReading("Held", value: "\(flow.end) · \(flow.retainedPercent())%")
                PlantReading("Recovery on processed mass", value: "\(flow.diversionPercent())%")
                Text(focus.improvement(flow)).font(.footnote).foregroundStyle(WakeInk.teal)
            }
        }
    }

    @ViewBuilder private func workshop(_ shift: EcoShift) -> some View {
        let line = station.order.line
        Section("Reclaim sorted material before pickup") {
            Picker("Build", selection: $station.order.line.project) { ForEach(EcoBuild.allCases) { Text($0.rawValue).tag($0) } }
            Stepper("Up to \(line.target) batches", value: $station.order.line.target, in: 0...5)
            Stepper("Protect \(line.reserve) min", value: $station.order.line.reserve, in: 0...150, step: 15)
            PlantReading("Completed / idle", value: "\(shift.work.batches) / \(shift.work.idle(line.project)) min")
            Text("Protected minutes reduce sorting time. The workshop can also use spare minutes.").font(.footnote)
            let completed = Set(station.log.filter { $0.batches > 0 }.map(\.project))
            if let project = shift.sorted.recommendProject(previous: completed) {
                Button("Choose by savings and variety · \(project.rawValue)") { station.prepareWorkshop(shift.sorted) }
            }
        }
        ForEach(EcoBuild.allCases) { project in recipe(project, work: shift.sorted) }
    }

    private func recipe(_ project: EcoBuild, work: EcoWork) -> some View {
        Section(project.rawValue) {
            ForEach(EcoStream.allCases) { material in
                if let qty = project.recipe[material] { PlantReading(material.rawValue, value: "\(qty) kg") }
            }
            PlantReading("Per batch", value: "\(project.minutes) min · \(project.credit(batches: 1)) pt")
            let count = project.batches(work.bins, labor: work.minutes - work.sorting, limit: 5)
            if count > 0 {
                Button("Plan \(count) available") {
                    station.order.line.project = project
                    station.order.line.target = count
                }
            } else { Text("Short on time or stock.").font(.footnote) }
        }
    }

    @ViewBuilder private func transfer(_ facts: EcoInputs, _ shift: EcoShift) -> some View {
        Section(facts.port.portName()) {
            Picker("Contract", selection: $station.order.freight.vendor) { ForEach(EcoVendor.allCases, id: \.self) { Text($0.rawValue) } }
            Picker("Dispatch", selection: $station.order.freight.pickup) { ForEach(EcoPickup.allCases, id: \.self) { Text($0.rawValue) } }
            Picker("Load first", selection: $station.order.freight.priority) { ForEach(EcoStream.allCases) { Text($0.rawValue).tag($0) } }
            Stepper("\(station.order.freight.trucks) trucks", value: $station.order.freight.trucks, in: 1...4)
            Stepper("Keep \(station.order.freight.retain) kg per sorted stream", value: $station.order.freight.retain, in: 0...100, step: 10)
            Text("Final day releases all stock. Mixed waste is always available to load.").font(.footnote)
        }
        weighbridge(shift.landing)
        calendar()
    }

    private func weighbridge(_ landing: EcoLanding) -> some View {
        Section("Pier weighbridge") {
            PlantReading("Window", value: "\(landing.window) min")
            PlantReading("Load / limit", value: "\(landing.loaded) / \(landing.capacity) kg")
            Text(landing.advice()).foregroundStyle(WakeInk.teal)
        }
    }

    private func calendar() -> some View {
        Section("Toggle pickup days · pier required") {
            ForEach(projected.filter { voyage.isPortCall(day: $0.day) }) { row in
                Button { station.order.freight.toggle(row.day, voyage: voyage) } label: {
                    let booked = station.order.freight.booked(day: row.day)
                    Label("Day \(row.day) · \(row.loaded()) kg landed", systemImage: booked ? "checkmark.circle.fill" : "circle")
                }
            }
        }
    }

    @ViewBuilder private func carbon(_ row: EcoRecord) -> some View {
        let audit = EcoAudit(rows: station.log, standard: station.order.standard)
        Section("Simulated points · day \(row.day)") {
            PlantReading("Materials", value: "\(row.carbon.source)")
            PlantReading("Disposal", value: "\(row.carbon.treatment)")
            PlantReading("Handling", value: "\(row.carbon.handling)")
            PlantReading(voyage.plant == nil ? "Energy estimate" : "Engine share", value: "\(row.carbon.plant)")
            PlantReading("Recovery credit", value: "−\(row.carbon.saved)")
            PlantReading("Net / cap", value: "\(row.carbon.net) / \(station.order.standard.cap(passengers: row.guests))")
            Text("Largest source · \(row.carbon.largestSource())").font(.headline)
        }
        Section("Passage budget") {
            standardPicker()
            PlantReading("Bank before today", value: "\(audit.closingGap()) pt")
            PlantReading("Available per day", value: "\(audit.remainingAllowance(days: voyage.days - voyage.day + 1, passengers: row.guests)) pt")
            Text("Unused allowance carries forward. Future budgets assume today’s guest count. Values use fictional game factors.").font(.footnote)
        }
    }

    private func standardPicker() -> some View {
        Picker("Target seal", selection: $station.order.standard) {
            ForEach(EcoStandard.allCases, id: \.self) { Text($0.rawValue) }
        }
    }

    @ViewBuilder private func audit() -> some View {
        let audit = EcoAudit(rows: station.log + projected, standard: station.order.standard)
        Section("Projected through arrival") {
            standardPicker()
            PlantReading("Highest seal", value: audit.seal()?.rawValue ?? "Pending")
            PlantReading("Diverted", value: "\(audit.diverted())% / \(audit.standard.goal.divert)%")
            PlantReading("Prevented", value: "\(audit.prevented())% / \(audit.standard.goal.prevent)%")
            PlantReading("Points per 100 guests", value: "\(audit.intensity()) / \(audit.standard.goal.carbon)")
            PlantReading("Longest clean run", value: "\(audit.longestRun()) days")
            ForEach(audit.gaps(), id: \.self) { Text($0).foregroundStyle(WakeInk.orange) }
            Text("A clean day stays inside the hold and carbon limits and meets prevention targets. Seal eligibility also requires two closed days, recovery and no overflow.").font(.footnote)
        }
        outlook(audit)
        projects(audit)
    }

    private func outlook(_ audit: EcoAudit) -> some View {
        Section("Hold outlook · current orders") {
            Text(EcoAudit(rows: projected, standard: audit.standard).recoveryWindow())
            if let worst = audit.worstDay() { Text("Tightest carbon margin · day \(worst.day)") }
            ForEach(projected) { row in
                PlantReading("Day \(row.day)", value: "\(row.volume()) L · \(row.carbon.net) pt")
            }
            Text("Includes scheduled assignments. Excludes future incidents.").font(.footnote)
        }
    }

    private func projects(_ audit: EcoAudit) -> some View {
        Section("Workshop output") {
            ForEach(EcoBuild.allCases) { project in
                let output = audit.projectStats(project)
                PlantReading(project.rawValue, value: "\(output.batches) × · \(output.mass) kg")
            }
        }
    }

    @ViewBuilder private func compare(_ lab: EcoLab, _ row: EcoRecord) -> some View {
        let options = segment == 0 ? lab.lineTrials() : (segment == 1 ? lab.vendors() : lab.refillTrials())
        let ranked = filtered ? lab.efficient(options, goal: goal) : options.sorted { goal.prefers($0.record, to: $1.record) }
        Section("Choose a trial for today") {
            Picker("Compare", selection: $segment) {
                Text("Labor").tag(0)
                Text("Trucks").tag(1)
                Text("Loans").tag(2)
            }.pickerStyle(.segmented)
            Picker("Aim", selection: $goal) { ForEach(EcoGoal.allCases, id: \.self) { Text($0.rawValue) } }
            Toggle("Hide inferior options", isOn: $filtered)
            Text("Compares cost, volume, recovery and carbon. Truck trials enable pickup at every pier.").font(.footnote)
            Button("Optimize workshop for \(goal.rawValue.lowercased())") { optimize(lab) }
            if let message { Text(message).foregroundStyle(WakeInk.teal) }
        }
        ForEach(ranked) { option in trial(option, baseline: row) }
    }

    private func optimize(_ lab: EcoLab) {
        let result = lab.bestProject(for: goal)
        message = result == station.order ? "No better project found." : "Selected \(result.line.project.rawValue) · \(result.line.target) batches."
        station.order = result
    }

    private func trial(_ option: EcoTrial, baseline: EcoRecord) -> some View {
        Button {
            station.order = option.order
            message = "Applied \(option.id)."
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Label(option.id, systemImage: option.order == station.order ? "checkmark.circle.fill" : "circle")
                Text("$\(option.record.charge) · \(option.record.volume()) L · \(option.record.recovered()) kg recovered")
                Text(option.improvements(baseline)).foregroundStyle(WakeInk.muted)
            }.font(.subheadline)
        }
    }

    @ViewBuilder private func journal() -> some View {
        let report = EcoAudit(rows: station.log, standard: station.order.standard)
        if station.log.isEmpty {
            Text("Post an order and close a watch to start the material ledger.")
        } else {
            Section("Closed watches") {
                PlantReading("Loss on processed mass", value: "\(report.wasteRate())%")
                if let stream = report.dominantLoss() { Text("Most disposal · \(stream.rawValue)") }
                PlantReading("Earned so far", value: report.seal()?.rawValue ?? "Pending")
                ShareLink(item: station.transferText(voyage)) { Label("Share manifests", systemImage: "square.and.arrow.up") }
            }
            Section("In / out / held · kg") {
                ForEach(EcoStream.allCases) { stream in
                    let row = report.balance(stream)
                    PlantReading(stream.rawValue, value: "\(row.made) / \(row.removed) / \(row.stock)")
                }
            }
            ForEach(station.log.reversed()) { row in
                DisclosureGroup("Day \(row.day) · \(row.volume()) L") { Text(row.manifest()).font(.footnote) }
            }
        }
    }
}
