import SwiftUI

struct WakePlanningLab: View {
    private struct Request: Equatable {
        let voyage: WakeVoyage
        let limits: WakePlanningLimits
        let priority: WakePlanningPriority
    }

    @EnvironmentObject private var ledger: WakeLedgerStore
    @State private var crew = 28
    @State private var allowance = 4_000
    @State private var priority = WakePlanningPriority.weakest
    @State private var choice = WakePlanningOption.Source.proposed
    @State private var result: [WakePlanningOption] = []
    @State private var calculated: Request?
    @State private var receipt: String?

    private var request: Request {
        Request(voyage: ledger.active, limits: WakePlanningLimits(crew: crew, allowance: allowance), priority: priority)
    }

    var body: some View {
        let input = request
        List {
            if ledger.active.isComplete {
                Section("Final watch") {
                    Text("This voyage has arrived with \(money(ledger.active.cash)) in reserve and passenger mood at \(ledger.active.mood)%. Open a sailing voyage to compare assignments.")
                }
            } else {
                Section("Watch constraints") {
                    Picker("Priority", selection: $priority) {
                        ForEach(WakePlanningPriority.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Text(priority.explanation).font(.footnote).foregroundStyle(WakeInk.muted)
                    Stepper("Crew ceiling · \(crew)", value: $crew, in: 0...ledger.active.crewCapacity)
                        .accessibilityIdentifier("lab.crew")
                    Stepper("Daily ceiling · \(money(allowance))", value: $allowance, in: 0...ledger.active.dailyBudgetLimit, step: 50)
                        .accessibilityIdentifier("lab.allowance")
                }
                if let selected = result.first(where: { $0.source == choice }) {
                    options(input)
                    changes(selected, baseline: input.voyage)
                } else {
                    ProgressView("Calculating service options")
                }
                if let receipt { Text(receipt).font(.callout).accessibilityIdentifier("lab.receipt") }
                if ledger.canUndo || ledger.canRedo {
                    Section("Posted edits") {
                        if ledger.canUndo {
                            Button("Undo allocation edit") { if ledger.undoEdit() { receipt = "Previous assignments restored." } }
                                .accessibilityIdentifier("lab.undo")
                        }
                        if ledger.canRedo {
                            Button("Redo allocation edit") { if ledger.redoEdit() { receipt = "Assignments reapplied." } }
                        }
                    }
                }
                if let selected = result.first(where: { $0.source == choice }) { projection(selected) }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(WakeInk.paper)
        .foregroundStyle(WakeInk.navy)
        .navigationTitle("Planning lab")
        .task(id: input) {
            guard !input.voyage.isComplete else { result = []; calculated = input; return }
            let options = await Task.detached(priority: .userInitiated) {
                WakeServicePlanner.compare(input.voyage, limits: input.limits, priority: input.priority)
            }.value
            guard !Task.isCancelled else { return }
            result = options
            calculated = input
        }
    }

    private func options(_ input: Request) -> some View {
        Section("Compare assignments") {
            ForEach(result) { item in
                Button {
                    choice = item.source
                    receipt = nil
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: WakeInk.gap) {
                        Image(systemName: choice == item.source ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(choice == item.source ? WakeInk.teal : WakeInk.muted)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.source.rawValue).font(.caption.weight(.semibold)).foregroundStyle(WakeInk.orange)
                            Text(item.title).font(.headline)
                            Text("\(item.preview.allocatedCrew) crew · \(money(item.preview.plannedSpend)) planned")
                            let watch = item.preview.forecast
                            Text("Average \(percent(watch.averageCoverage)) · Lowest \(percent(watch.weakestCoverage))")
                            if !input.limits.admits(item.preview) { Text("Above your comparison limits").foregroundStyle(WakeInk.orange) }
                        }.font(.subheadline)
                    }
                    .frame(maxWidth: .infinity, minHeight: WakeInk.touch, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(choice == item.source ? .isSelected : [])
                .accessibilityIdentifier("lab.option." + item.source.rawValue)
            }
        }
    }

    private func changes(_ selected: WakePlanningOption, baseline: WakeVoyage) -> some View {
        Section {
            ForEach(WakeDepartment.allCases) { station in
                let before = baseline.allocation(for: station)
                let after = selected.preview.allocation(for: station)
                let target = baseline.demandProfile.allocations[station] ?? station.openingAllocation
                let beforeFit = baseline.coverage(for: station, target: target)
                let afterFit = selected.preview.coverage(for: station, target: target)
                VStack(alignment: .leading, spacing: 4) {
                    Label(station.title, systemImage: station.symbol).font(.headline)
                    Text("Crew \(before.crew) → \(after.crew) · Allowance \(money(before.budget)) → \(money(after.budget))")
                    Text("Watch coverage \(percent(beforeFit)) → \(percent(afterFit))").foregroundStyle(WakeInk.muted)
                }.font(.subheadline).accessibilityElement(children: .combine)
            }
            if selected.preview.allocations == baseline.allocations {
                Label("These assignments are already posted", systemImage: "checkmark.circle")
                    .font(.subheadline).foregroundStyle(WakeInk.teal)
            } else {
                Button {
                    guard calculated == request else { return }
                    if ledger.commitPlan(selected.preview.allocations) { receipt = "Posted all five assignments for day \(baseline.day)." }
                    else { receipt = ledger.storageNotice ?? "The voyage changed. Review the current watch and try again." }
                } label: {
                    Label("Post these assignments", systemImage: "checkmark.seal")
                        .font(.headline).frame(minHeight: WakeInk.touch)
                }.disabled(calculated != request).accessibilityIdentifier("lab.apply")
            }
        } header: { Text("Department changes") } footer: { Text("Posted → selected. The five assignments are saved as one edit.") }
    }

    private func projection(_ selected: WakePlanningOption) -> some View {
        Section {
            Text("Assumes these assignments stay fixed. Each watch updates route demand, strain, mood and available reserve. Incident costs and mood effects are excluded.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
            ForEach(selected.outlook) { watch in
                VStack(alignment: .leading, spacing: 5) {
                    Text("Day \(watch.day) · \(watch.window)").font(.headline)
                    Text("\(money(watch.cost)) used · \(money(watch.closingReserve)) left · Mood \(watch.mood)%")
                        .font(.subheadline.monospacedDigit())
                    Text("Lowest coverage at \(watch.weakest.title.lowercased()) · Handover strain \(watch.handoverStrain)/3")
                        .font(.footnote).foregroundStyle(WakeInk.muted)
                }.accessibilityElement(children: .combine)
            }
        } header: { Text("Remaining watches") }
    }

    private func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
    private func money(_ value: Int) -> String { value.formatted(.currency(code: "USD").precision(.fractionLength(0))) }
}
