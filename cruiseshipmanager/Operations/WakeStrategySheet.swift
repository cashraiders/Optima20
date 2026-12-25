import SwiftUI

struct WakeStrategySheet: View {
    @EnvironmentObject private var ledger: WakeLedgerStore
    @Binding var strategy: WakeProjectionPlan
    @State private var note: String?
    @State private var replacing = false

    var body: some View {
        let baseline = ledger.active
        let proposed = strategy.preview(in: ledger)
        let forecast = proposed.forecast
        VStack(alignment: .leading, spacing: 15) {
            WakeFolioMark(title: "Service strategy")
            Menu {
                Button("Posted assignments") { select(.active) }
                ForEach(WakeServicePreset.allCases) { plan in
                    Button(plan.title) { select(.preset(plan)) }
                }
                if ledger.savedPlanPreview != nil {
                    Button("Saved assignments") { select(.saved) }
                }
            } label: {
                HStack {
                    Text(strategy.title).font(.headline)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                }
                .foregroundStyle(WakeInk.navy)
                .padding(.horizontal, 14).frame(minHeight: 48)
                .background(WakeInk.surface, in: RoundedRectangle(cornerRadius: WakeInk.buttonRadius))
            }
            .accessibilityLabel("Service strategy, \(strategy.title)")
            .accessibilityIdentifier("projection.strategy")
            if case let .preset(preset) = strategy {
                Text(preset.detail).font(.subheadline).foregroundStyle(WakeInk.muted)
            }
            WakeAdaptivePair {
                WakeLedgerPair(title: "Crew posted", value: "\(proposed.allocatedCrew) / \(proposed.crewCapacity)")
            } second: {
                WakeLedgerPair(title: "Daily service", value: WakeWorkingFormat.dollars(proposed.plannedSpend))
            }
            if proposed.allocations != baseline.allocations {
                let difference = proposed.plannedSpend - baseline.plannedSpend
                Text("Compared with posted assignments: \(WakeWorkingFormat.signedCash(difference)) per day.")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(WakeInk.teal)
            }
            Text("\(forecast.serviceWindow) · projected closing mood \(forecast.moodAfterClose)%.")
                .font(.subheadline.weight(.medium)).foregroundStyle(WakeInk.navy)
            Text("Lowest watch service coverage: \(forecast.weakest.title), \(Int((forecast.weakestCoverage * 100).rounded()))%.")
                .font(.subheadline).foregroundStyle(WakeInk.muted)
            if let message = strainMessage(proposed, department: forecast.weakest) {
                Text(message).font(.footnote.weight(.medium)).foregroundStyle(WakeInk.orange)
            }
            if baseline.allocations != proposed.allocations {
                Button {
                    if strategy.apply(to: ledger) {
                        select(.active)
                        note = "Assignments posted for this watch."
                    } else { note = "These assignments could not be posted." }
                } label: { WakeSignedAction(text: "Post these assignments", symbol: "checkmark") }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("projection.apply")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { undoButton; redoButton }
                VStack(alignment: .leading, spacing: 8) { undoButton; redoButton }
            }
            Button {
                if ledger.savedPlanPreview != nil { replacing = true } else { save() }
            } label: {
                Label("Save posted assignments", systemImage: "bookmark")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: WakeInk.touch)
            }
            .disabled(ledger.savedPlanPreview?.allocations == baseline.allocations)
            .accessibilityIdentifier("projection.save")
            if let note {
                Text(note).font(.footnote).foregroundStyle(WakeInk.teal)
            }
        }
        .confirmationDialog("Replace saved assignments?", isPresented: $replacing) {
            Button("Replace saved assignments") { save() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The currently posted crew and budget will replace this voyage’s saved plan.") }
    }

    private func strainMessage(_ voyage: WakeVoyage, department: WakeDepartment) -> String? {
        let level = voyage.carryover(for: department)
        guard level > 0 else { return nil }
        return "\(department.title) carries \(level) of 3 levels of follow-up work into this watch."
    }

    private func select(_ plan: WakeProjectionPlan) {
        strategy = plan
        note = nil
    }

    private func save() {
        note = ledger.savePlan() ? "Posted assignments saved for this voyage." : "These assignments could not be saved."
    }

    private var undoButton: some View {
        Button {
            if ledger.undoEdit() { select(.active); note = "Previous assignments restored." }
        } label: { Label("Undo", systemImage: "arrow.uturn.backward").frame(minHeight: WakeInk.touch) }
            .buttonStyle(.bordered).disabled(!ledger.canUndo).accessibilityIdentifier("projection.undo")
    }

    private var redoButton: some View {
        Button {
            if ledger.redoEdit() { select(.active); note = "Assignments reapplied." }
        } label: { Label("Redo", systemImage: "arrow.uturn.forward").frame(minHeight: WakeInk.touch) }
            .buttonStyle(.bordered).disabled(!ledger.canRedo).accessibilityIdentifier("projection.redo")
    }
}
