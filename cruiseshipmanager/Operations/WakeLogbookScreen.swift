import SwiftUI

private enum WakeEntryScope: String, CaseIterable {
    case all = "All"
    case watches = "Watches"
    case incidents = "Incidents"

    func includes(_ entry: WakeLogEntry) -> Bool {
        switch self {
        case .all: true
        case .watches: entry.kind == .watch
        case .incidents: entry.kind == .incident
        }
    }
}

struct WakeLogbookScreen: View {
    @EnvironmentObject private var ledger: WakeLedgerStore
    @State private var scope = WakeEntryScope.all

    var body: some View {
        let voyage = ledger.active
        let entries = voyage.history.reversed().filter(scope.includes)
        WakePaperScroll {
            WakeWorkingHeader(mark: "Voyage record  /  \(voyage.name)", title: "Logbook", detail: "Read the watch reports and decisions recorded along the passage.")
            NavigationLink(value: WakeInstrumentRoute.history) {
                HStack {
                    Label("Watch analysis", systemImage: "waveform.path.ecg").font(.headline)
                    Spacer()
                    Image(systemName: "arrow.right")
                }
                .foregroundStyle(WakeInk.teal)
                .padding(.horizontal, 15).frame(minHeight: 48)
                .background(WakeInk.tint, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("logbook.analysis")
            if let reports = voyage.dispatchLog {
                NavigationLink { StationAccounts(history: reports, voyage: voyage) } label: {
                    Label("Operations ledger", systemImage: "list.bullet.rectangle").frame(minHeight: 44)
                }.accessibilityIdentifier("logbook.operations")
            }
            if let charter = voyage.charter {
                NavigationLink { CharterBoard() } label: {
                    Label(charter.terms.name, systemImage: "flag.checkered").frame(minHeight: 44)
                }.accessibilityIdentifier("logbook.charter")
            }
            if let press = voyage.press, !press.log.isEmpty {
                NavigationLink { PressLibrary(issues: press.log, voyage: voyage.name) } label: {
                    Label("The Wake · Back issues", systemImage: "newspaper").frame(minHeight: 44)
                }.accessibilityIdentifier("logbook.paper")
            }
            Picker("Entry type", selection: $scope) {
                ForEach(WakeEntryScope.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            if entries.isEmpty {
                WakeRuledPanel {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(scope == .incidents ? "No responses filed" : "No watches closed")
                            .font(.headline).foregroundStyle(WakeInk.navy)
                        Text(scope == .incidents ? "A resolved incident adds a record of your response here." : "Close a watch on the bridge to record its service and spending report.")
                            .font(.subheadline).foregroundStyle(WakeInk.muted)
                    }
                    .padding(18)
                }
            } else {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(entries) { entry in
                        WakeEntrySlip(entry: entry)
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .registerWatchInstruments()
    }
}

private struct WakeEntrySlip: View {
    let entry: WakeLogEntry

    private var mark: (String, String) {
        switch entry.kind {
        case .opening: ("Departure", "arrow.up.forward")
        case .watch: ("Watch report", "clock")
        case .incident: ("Incident response", "waveform.path.ecg")
        case .completion: ("Arrival", "flag.checkered")
        }
    }

    var body: some View {
        WakeRuledPanel {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: mark.1).foregroundStyle(WakeInk.teal).accessibilityHidden(true)
                WakeFolioMark(title: mark.0)
                Spacer(minLength: 4)
                Text("Day \(entry.day)")
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .foregroundStyle(WakeInk.muted)
            }
            .padding(.horizontal, 15).padding(.vertical, 11)
            .background(WakeInk.tint.opacity(0.55), in: UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16))
            VStack(alignment: .leading, spacing: 7) {
                Text(entry.title)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(WakeInk.navy)
                Text(entry.detail)
                    .font(.subheadline)
                    .foregroundStyle(WakeInk.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if entry.cashDelta != 0 || entry.moodDelta != 0 {
                    Text(deltaCaption)
                        .font(.system(.caption, design: .monospaced, weight: .semibold))
                        .foregroundStyle(WakeInk.teal)
                        .padding(.top, 4)
                }
            }
            .padding(15)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("log.\(entry.kind.rawValue).\(entry.day)")
    }

    private var deltaCaption: String {
        var items: [String] = []
        if entry.cashDelta != 0 { items.append(WakeWorkingFormat.signedCash(entry.cashDelta)) }
        if entry.moodDelta != 0 { items.append(WakeWorkingFormat.signedMood(entry.moodDelta)) }
        return items.joined(separator: "  ·  ")
    }
}
