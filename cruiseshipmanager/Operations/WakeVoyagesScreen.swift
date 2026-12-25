import SwiftUI

struct WakeVoyagesScreen: View {
    var isModal = false
    @EnvironmentObject private var ledger: WakeLedgerStore
    @Environment(\.dismiss) private var dismiss
    @State private var composing = false
    @State private var created = false

    var body: some View {
        WakePaperScroll {
            WakeWorkingHeader(mark: "Passage register", title: "Voyages", detail: "Open a passage to work its next watch or review its final record.")
            Button { composing = true } label: {
                WakeSignedAction(text: "Plan a voyage", symbol: "plus")
            }
            .buttonStyle(.plain)
            if let message = ledger.storageNotice {
                Text(message).font(.footnote).foregroundStyle(WakeInk.orange)
            }
            LazyVStack(alignment: .leading, spacing: 13) {
                ForEach(ledger.voyages.reversed()) { voyage in
                    Button {
                        ledger.selectVoyage(voyage.id)
                        if ledger.active.id == voyage.id { dismiss() }
                    } label: {
                        voyageTicket(voyage)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens this voyage on the bridge.")
                }
            }
        }
        .navigationTitle("Voyage register")
        .toolbar {
            if isModal {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .sheet(isPresented: $composing, onDismiss: {
            if created {
                created = false
                dismiss()
            }
        }) {
            NavigationStack {
                WakeVoyageComposer { created = true }
            }
        }
    }

    private func voyageTicket(_ voyage: WakePassageTicket) -> some View {
        let current = voyage.id == ledger.active.id
        return WakeRuledPanel {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    WakeFolioMark(title: voyage.isComplete ? "Arrived  /  \(voyage.days) days" : "Under way  /  Day \(voyage.day) of \(voyage.days)")
                    Spacer(minLength: 4)
                    Image(systemName: current ? "checkmark.circle.fill" : "chevron.right")
                        .foregroundStyle(current ? WakeInk.teal : WakeInk.muted)
                        .accessibilityLabel(current ? "Current voyage" : "Open voyage")
                }
                Text(voyage.name)
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .foregroundStyle(WakeInk.navy)
                Text("\(voyage.route.origin) → \(voyage.route.destination)")
                    .font(.subheadline)
                    .foregroundStyle(WakeInk.muted)
                if voyage.isComplete {
                    Divider()
                    Text("Final mood \(voyage.mood)/100  ·  Reserve \(WakeWorkingFormat.dollars(voyage.cash))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(WakeInk.teal)
                }
            }
            .padding(17)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct WakeVoyageComposer: View {
    var onCreated: (() -> Void)? = nil
    @EnvironmentObject private var ledger: WakeLedgerStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var route = WakeRoute.riviera
    @State private var days = 7
    @State private var error: String?
    @FocusState private var editingName: Bool

    private var cleanName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var validName: Bool {
        !cleanName.isEmpty && cleanName.count <= 64
    }

    var body: some View {
        WakePaperScroll {
            WakeWorkingHeader(mark: "Departure papers", title: "Plan a voyage", detail: "Name the passage, set its route and choose how many days to operate.")
            VStack(alignment: .leading, spacing: 9) {
                WakeFolioMark(title: "Voyage name")
                TextField("Voyage name", text: $name)
                    .accessibilityLabel("Voyage name")
                    .font(.headline)
                    .foregroundStyle(WakeInk.navy)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .focused($editingName)
                    .onSubmit { editingName = false }
                    .padding(15)
                    .background(WakeInk.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(WakeInk.line).allowsHitTesting(false) }
                if cleanName.count > 64 {
                    Text("Choose a name of 64 characters or fewer.")
                        .font(.caption).foregroundStyle(WakeInk.orange)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                WakeFolioMark(title: "Passage")
                WakeRuledPanel {
                    ForEach(WakeRoute.allCases) { candidate in
                        routeButton(candidate)
                        if candidate != WakeRoute.allCases.last {
                            Rectangle().fill(WakeInk.line).frame(height: 1).padding(.leading, 17)
                        }
                    }
                }
            }
            WakeRuledPanel {
                Stepper(value: $days, in: 3...14) {
                    VStack(alignment: .leading, spacing: 5) {
                        WakeFolioMark(title: "Duration")
                        Text("\(days) days").font(.headline).foregroundStyle(WakeInk.navy)
                    }
                }
                .accessibilityLabel("Voyage duration")
                .accessibilityValue("\(days) days")
                .padding(16)
                Divider()
                HStack {
                    Text("Opening reserve")
                    Spacer()
                    Text(WakeWorkingFormat.dollars(days * 4_000))
                        .fontWeight(.semibold)
                }
                .font(.subheadline)
                .foregroundStyle(WakeInk.navy)
                .padding(16)
            }
            if let error {
                Text(error).font(.subheadline).foregroundStyle(WakeInk.orange)
            }
            Button(action: create) {
                WakeSignedAction(text: "Open voyage", symbol: "arrow.forward", fill: validName ? WakeInk.orange : WakeInk.muted)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("voyage.open")
            .disabled(!validName)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("New voyage")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        }
    }

    private func routeButton(_ candidate: WakeRoute) -> some View {
        Button {
            route = candidate
            editingName = false
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(candidate.title).font(.headline).foregroundStyle(WakeInk.navy)
                    Text("\(candidate.origin) → \(candidate.destination)")
                        .font(.subheadline).foregroundStyle(WakeInk.muted)
                }
                Spacer(minLength: 4)
                Image(systemName: candidate == route ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(candidate == route ? WakeInk.teal : WakeInk.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(candidate == route ? .isSelected : [])
    }

    private func create() {
        guard ledger.createVoyage(name: cleanName, route: route, days: days) else {
            error = ledger.storageNotice ?? (ledger.voyages.count >= 2_000
                ? "The archive is full. Export your voyages in Data management before starting a new archive."
                : "Choose a voyage name between 1 and 64 characters and a duration between 3 and 14 days.")
            return
        }
        onCreated?()
        dismiss()
    }
}
