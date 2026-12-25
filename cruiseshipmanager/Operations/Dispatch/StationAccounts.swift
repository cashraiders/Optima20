import SwiftUI

struct DispatchOutlook: View {
    let voyage: WakeVoyage
    @State private var buffer = 0
    @State private var target = 1_000
    @State private var rows: [ProjectedSettlement] = []
    @State private var computed: DispatchHorizon?

    var body: some View {
        let scenario = DispatchHorizon(source: voyage, buffer: buffer, threshold: target)
        List {
            Section {
                Stepper("Daily incidents · $\(buffer)", value: $buffer, in: 0...1000, step: 50)
                Stepper("Arrival floor · $\(target)", value: $target, in: 0...10_000, step: 250)
            } footer: {
                Text("Uses posted orders. A hypothetical incident charge is taken before each close. The rehearsal never changes the voyage.")
            }
            if computed == scenario, let arrival = rows.last {
                projection(scenario, last: arrival)
                Section("Watch detail") {
                    ForEach(rows) { day in
                        DisclosureGroup {
                            itemized(day)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Day \(day.day) · $\(day.balance) left").font(.headline)
                                Text(day.reconciliation()).font(.footnote).foregroundStyle(WakeInk.muted)
                            }.accessibilityIdentifier("dispatch.day.\(day.day)")
                        }
                    }
                }
            } else { ProgressView("Running the posted orders") }
        }
        .navigationTitle("Rehearsal")
        .task(id: scenario) { await update(scenario) }
    }

    private func update(_ scenario: DispatchHorizon) async {
        let job = Task.detached(priority: .userInitiated) { scenario.calculate() }
        let values = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
        guard !Task.isCancelled else { return }
        rows = values
        computed = scenario
    }

    private func projection(_ scenario: DispatchHorizon, last: ProjectedSettlement) -> some View {
        Section("Arrival outlook") {
            Text("$\(last.balance) remaining").font(WakeInk.deckTitle).foregroundStyle(WakeInk.teal)
                .accessibilityIdentifier("dispatch.balance")
            Text(scenario.firstConcern(rows))
            let slack = scenario.slack(rows)
            Text(slack < 0 ? "Find about $\(-slack) per day to meet the plan." : "About $\(slack) per day above the floor.")
                .font(.subheadline).foregroundStyle(WakeInk.muted)
        }
    }

    private func itemized(_ day: ProjectedSettlement) -> some View {
        VStack(spacing: 10) {
            LabeledContent("Opening", value: "$\(day.opening)")
            LabeledContent("Incident buffer", value: "$\(day.contingency)")
            LabeledContent("Departments", value: "$\(day.desk.service)")
            ForEach(day.desk.lines) { line in
                LabeledContent(line.office.rawValue, value: "$\(line.paid) · \(WakeWorkingFormat.signedMood(line.effect))")
            }
        }.font(.subheadline.monospacedDigit())
    }
}

struct StationAccounts: View {
    let history: [OfficeDay]
    let voyage: WakeVoyage
    @State private var filter: ShipOffice?
    @State private var exceptionsOnly = false

    var body: some View {
        let reports = history.filter { report in
            report.lines.contains { line in
                (filter == nil || line.office == filter) && (!exceptionsOnly || line.paid < line.quote.cost || line.effect < 0)
            }
        }
        List {
            Section {
                Picker("Service", selection: $filter) {
                    Text("All desks").tag(ShipOffice?.none)
                    ForEach(ShipOffice.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }
                Toggle("Losses or shortfalls", isOn: $exceptionsOnly)
                ShareLink(item: OfficeStatement.report(history, for: voyage)) {
                    Label("Share full report", systemImage: "square.and.arrow.up")
                }
            }
            if reports.isEmpty { Text("No matching watch reports.") }
            else {
                if let filter { breakdown(OfficeStatement(office: filter, reports: reports)) }
                ForEach(reports.reversed()) { report in
                    Section("Day \(report.day) · All desks $\(report.extra)") {
                        ForEach(report.lines.filter { entry in
                            (filter == nil || entry.office == filter) && (!exceptionsOnly || entry.paid < entry.quote.cost || entry.effect < 0)
                        }) { entry in
                            receipt(entry)
                        }
                    }
                }
            }
        }
        .navigationTitle("Operations ledger")
    }

    private func breakdown(_ account: OfficeStatement) -> some View {
        let figures = account.totals()
        return Section("Matching days") {
            LabeledContent("Paid", value: "$\(figures.expense)")
            LabeledContent("Unfunded", value: "$\(figures.lost)")
            LabeledContent("Mood before limits", value: "\(figures.mood)")
            Text(account.trend()).foregroundStyle(WakeInk.teal)
        }
    }

    private func receipt(_ entry: OfficeReceipt) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(entry.office.rawValue, systemImage: entry.office.symbol).font(.headline)
            Text("$\(entry.paid) of $\(entry.quote.cost) · \(WakeWorkingFormat.signedMood(entry.effect))")
                .monospacedDigit().foregroundStyle(WakeInk.teal)
            Text(entry.quote.summary).font(.subheadline).foregroundStyle(WakeInk.muted)
        }
    }
}
