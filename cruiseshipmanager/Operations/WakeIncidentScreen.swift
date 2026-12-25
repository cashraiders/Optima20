import SwiftUI

struct WakeIncidentScreen: View {
    var isModal = false
    @EnvironmentObject private var ledger: WakeLedgerStore
    @Environment(\.dismiss) private var dismiss
    @State private var response: WakeResponse?
    @State private var failure: String?

    var body: some View {
        let voyage = ledger.active
        WakePaperScroll {
            if let incident = voyage.pendingIncident {
                WakeWorkingHeader(mark: "Incident report  /  Day \(voyage.day)", title: incident.title, detail: incident.detail)
                HStack(spacing: 12) {
                    WakeDepartmentStamp(department: incident.department)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Responsible department").font(.caption).foregroundStyle(WakeInk.muted)
                        Text(incident.department.title).font(.headline).foregroundStyle(WakeInk.navy)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    WakeFolioMark(title: "Available responses")
                    ForEach(incident.options) { option in
                        responseCard(option, available: voyage.cash)
                    }
                }
                if let failure {
                    Text(failure).font(.subheadline).foregroundStyle(WakeInk.orange)
                }
                Text("Reserve on hand · \(WakeWorkingFormat.dollars(voyage.cash))")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(WakeInk.muted)
            } else if let response {
                WakeWorkingHeader(mark: "Response recorded  /  Day \(voyage.day)", title: response.title, detail: response.report)
                WakeRuledPanel {
                    WakeAdaptivePair {
                        WakeLedgerPair(title: "Reserve after response", value: WakeWorkingFormat.dollars(voyage.cash))
                    } second: {
                        WakeLedgerPair(title: "Passenger mood", value: "\(voyage.mood) / 100")
                    }
                    .padding(18)
                }
                Button { dismiss() } label: { WakeSignedAction(text: "Return to voyage", symbol: "checkmark") }
                    .buttonStyle(.plain)
            } else {
                WakeWorkingHeader(mark: "Watch report  /  Day \(voyage.day)", title: "No open incident", detail: voyage.isComplete ? "The voyage is complete. Its watch reports are filed in the logbook." : "All calls on this watch have been handled. You can now close the watch from the bridge.")
                Button { dismiss() } label: { WakeSignedAction(text: "Return to voyage", symbol: "arrow.backward") }
                    .buttonStyle(.plain)
            }
        }
        .navigationTitle("Incident report")
        .toolbar {
            if isModal {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
    }

    private func responseCard(_ option: WakeResponse, available: Int) -> some View {
        let affordable = option.cost <= available
        return Button {
            if ledger.resolveIncident(option.id) { response = option }
            else { failure = "The response could not be applied. Check the current reserve and choose an available response." }
        } label: {
            WakeRuledPanel {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(option.title).font(.headline).foregroundStyle(WakeInk.navy)
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.right")
                            .font(.subheadline.weight(.bold)).foregroundStyle(WakeInk.orange)
                            .accessibilityHidden(true)
                    }
                    Text(option.detail).font(.subheadline).foregroundStyle(WakeInk.muted)
                    Label(option.cost == 0 ? "No expense" : WakeWorkingFormat.dollars(option.cost) + " expense", systemImage: "banknote")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WakeInk.teal)
                    Text(option.moodDelta == 0 ? "Mood holds steady" : WakeWorkingFormat.signedMood(option.moodDelta))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WakeInk.navy)
                    if !affordable {
                        Text("Exceeds available reserve").font(.caption).foregroundStyle(WakeInk.orange)
                    }
                }
                .padding(16)
            }
            .contentShape(Rectangle())
        }
        .multilineTextAlignment(.leading)
        .buttonStyle(.plain)
        .accessibilityIdentifier("incident.response.\(option.id)")
        .disabled(!affordable)
        .accessibilityHint("Records this response in the logbook.")
    }
}
