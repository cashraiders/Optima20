import SwiftUI

struct PressDeliveryDesk: View {
    @Binding var station: PressStation
    let voyage: WakeVoyage

    var body: some View {
        let brief = PressBrief(voyage)
        let edition = PressEdition(station: station, brief: brief)
        List {
            stock(edition)
            channels(edition)
            Section {
                ForEach(edition.issue.readers) { group in reader(group) }
            } header: { Text("Collection order") }
            footer: { Text("Screens serve up to 100 readers. Racks serve the remaining requests in order. Families share a copy between two people.") }
        }.navigationTitle("Distribution")
    }

    private func stock(_ edition: PressEdition) -> some View {
        let watches = PressPlanner(station: station, brief: edition.run.brief).untilSupply(voyage)
        let required = station.delivery.orderToCover(station.lineup, watches: watches)
        return Section("Paper locker") {
            LabeledContent("Opening stock", value: "\(station.delivery.paper) sheets")
            Stepper("Order \(station.delivery.pickup) sheets", value: $station.delivery.pickup, in: 0...600, step: 20)
            if edition.run.brief.call.alongside {
                Button("Order for \(watches) days · \(required) sheets") { station.delivery.pickup = required }
                    .disabled(required == station.delivery.pickup)
            } else { Text("Orders wait for the next port.").foregroundStyle(WakeInk.muted) }
            LabeledContent("Loaded today", value: "\(edition.issue.supplied)")
            LabeledContent("After printing", value: "\(edition.issue.paperLeft) / 1,200")
        }
    }

    private func channels(_ edition: PressEdition) -> some View {
        let run = edition.run
        return Section {
            Stepper("Print \(station.delivery.copies) copies", value: $station.delivery.copies, in: 0...240, step: 10)
                .accessibilityIdentifier("press.copies")
            Toggle("Digital screens", isOn: $station.delivery.digital)
            Toggle("Cabin delivery", isOn: $station.delivery.door)
            LabeledContent("Printed", value: "\(edition.issue.printed) × \(run.lineup.page.stockPerCopy()) sheets")
            LabeledContent("Digital slots left", value: "\(edition.distribution.digitalLeft)")
            LabeledContent("Distribution slots", value: "\(station.delivery.distributionSlots(run.brief))")
        } footer: {
            Text(edition.distribution.limitingFactor(run, plan: station.delivery))
        }
    }

    private func reader(_ row: ReaderTally) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(row.id.rawValue, value: "\(row.reads) of \(row.demand)").font(.headline)
            ProgressView(value: Double(row.servedPercent()), total: 100).tint(WakeInk.teal)
            Text("\(row.copies) copies · \(row.digital) screens · \(row.returning) subscribers next watch")
                .font(.footnote)
            Text(row.id.favorites().map(\.rawValue).joined(separator: " / ")).font(.caption).foregroundStyle(WakeInk.muted)
            if station.delivery.priority.first != row.id {
                Button("Serve first") { station.delivery.givePriority(to: row.id) }.buttonStyle(.borderless)
            }
        }.padding(.vertical, 4)
    }
}

struct PressTrials: View {
    enum Trial: String, CaseIterable { case lead = "Lead", pages = "Layout", print = "Delivery" }
    @Binding var station: PressStation
    let brief: PressBrief
    @State private var trial: Trial = .lead
    @State private var goal: PressObjective = .reach
    @State private var rows: [PressCandidate] = []
    @State private var report: String?

    private struct Input: Equatable {
        let station: PressStation
        let trial: Trial
        let goal: PressObjective
    }

    var body: some View {
        let query = Input(station: station, trial: trial, goal: goal)
        List {
            controls()
            if let report { Text(report).foregroundStyle(WakeInk.teal) }
            if rows.isEmpty { ProgressView("Comparing print plans") }
            ForEach(rows) { candidate in entry(candidate) }
        }.navigationTitle("Edition trials")
            .task(id: query) { await evaluate(query) }
    }

    private func controls() -> some View {
        Section {
            Picker("Test", selection: $trial) {
                ForEach(Trial.allCases, id: \.self) { Text($0.rawValue) }
            }.pickerStyle(.segmented)
            Picker("Rank by", selection: $goal) {
                ForEach(PressObjective.allCases, id: \.self) { Text($0.rawValue) }
            }
        } footer: {
            switch trial {
            case .lead: Text("Each story takes a turn on the front page. Space and hours are assigned in order.")
            case .pages: Text("Try three formats with automatic cuts. Locked stories keep their assignments.")
            case .print: Text("Each distribution plan competes at 25 print quantities. Only the best quantity per plan is shown.")
            }
        }
    }

    private func evaluate(_ input: Input) async {
        rows = []
        let planner = PressPlanner(station: input.station, brief: brief)
        let choices = await Task.detached(priority: .userInitiated) {
            let proposals = switch input.trial {
            case .lead: planner.rivalLeads()
            case .pages: planner.pageTrials()
            case .print: planner.deliveryOptions(input.goal)
            }
            return input.goal.rank(proposals)
        }.value
        if !Task.isCancelled { rows = choices }
    }

    private func entry(_ plan: PressCandidate) -> some View {
        let changes = plan.changes(from: station)
        return Section {
            LabeledContent(plan.id, value: "\(goal.points(plan.issue)) pt").font(.headline)
            Text("\(plan.issue.audience()) reads · \(plan.issue.circulation()) subscribers · $\(plan.issue.expense)")
            Text(changes.isEmpty ? "Current draft" : changes.joined(separator: " · ")).font(.footnote).foregroundStyle(WakeInk.muted)
            if !changes.isEmpty {
                Button("Use plan") {
                    station.apply(plan)
                    report = "Applied \(plan.id) to the draft."
                }.accessibilityIdentifier("press.use")
            }
        }
    }
}

struct PressOutlook: View {
    let station: PressStation
    let voyage: WakeVoyage
    @State private var refresh = false
    @State private var issues: [PressIssue] = []

    var body: some View {
        List {
            Section {
                Toggle("Rotate unlocked stories", isOn: $refresh)
            } footer: { Text("Test the same plan every day or refresh future topics. This forecast excludes new incident charges.") }
            if issues.isEmpty { ProgressView("Running the publication schedule") }
            else {
                summary(PressArchive(issues: issues))
                ForEach(issues) { issue in
                    NavigationLink { PressReaderView(issue: issue, name: voyage.name) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Day \(issue.day) · \(issue.port)").font(.headline)
                            Text("\(issue.audience()) reads · \(issue.printed) printed · \(issue.paperLeft) sheets left").font(.footnote)
                        }
                    }
                }
            }
        }.navigationTitle("Circulation outlook")
            .task(id: refresh) { await project(refresh) }
    }

    private func summary(_ archive: PressArchive) -> some View {
        Section("Through arrival") {
            Text("\(archive.totalReads()) reads").font(WakeInk.deckTitle)
            if let day = archive.firstPaperShortage(for: station.delivery) {
                Text("First limited print run on day \(day)").foregroundStyle(WakeInk.orange)
            }
            Text("Forecast press fees · $\(issues.reduce(0) { $0 + $1.expense })")
        }
    }

    private func project(_ rotate: Bool) async {
        issues = []
        let voyage = voyage
        let model = PressPlanner(station: station, brief: PressBrief(voyage))
        let task = Task.detached(priority: .userInitiated) { model.forecast(voyage, refresh: rotate) }
        let result = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
        if !Task.isCancelled { issues = result }
    }
}

