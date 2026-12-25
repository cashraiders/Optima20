import SwiftUI

struct WakeWatchAnalysisScreen: View {
    @EnvironmentObject private var ledger: WakeLedgerStore
    @StateObject private var lens = WakeHistoryLens()

    var body: some View {
        let voyage = ledger.active
        let days = WakePlotLedger.recordedDays(aboard: voyage)
        let index = lens.index(in: days)
        let day = days[index]
        let points = WakePlotLedger.historyLine(days, measure: lens.measure)
        WakePaperScroll {
            VStack(alignment: .leading, spacing: 7) {
                WakeFolioMark(title: "Passage history  /  \(voyage.name)")
                Text("Watch analysis").font(WakeInk.deckTitle).accessibilityAddTraits(.isHeader)
                Text("Inspect the last recorded balance or passenger mood for each day, including the open watch.")
                    .font(.subheadline).foregroundStyle(WakeInk.muted)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    metricChoice(.reserve)
                    metricChoice(.mood)
                }
                let amount = lens.measure == .reserve ? WakeWorkingFormat.dollars(day.reserve) : "\(day.mood)% mood"
                Text("Day \(day.day) · \(amount)")
                    .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                    .foregroundStyle(WakeInk.orange).accessibilityIdentifier("instrument.reading")
                WakeTraceAdapter(points: points, index: index, metric: lens.measure.rawValue,
                                 ceiling: lens.measure == .mood ? 100 : nil) { lens.inspected = $0 }
                    .frame(height: 154)
                WakeTraceStepper(caption: "Day \(day.day) of \(voyage.days)", index: index, count: days.count) {
                    lens.inspected = $0
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                WakeFolioMark(title: "Day \(day.day) entries")
                WakeAdaptivePair {
                    WakeLedgerPair(title: "Total expenses", value: WakeWorkingFormat.dollars(day.outlay))
                } second: {
                    WakeLedgerPair(title: "Responses filed", value: "\(day.responses)")
                }
                if index > 0 {
                    let previous = days[index-1]
                    let difference = lens.measure == .mood ? WakeWorkingFormat.signedMood(day.mood - previous.mood)
                        : WakeWorkingFormat.signedCash(day.reserve - previous.reserve)
                    Text("Change since day \(previous.day): \(difference).")
                        .font(.subheadline).foregroundStyle(WakeInk.muted)
                }
                if day.day == voyage.day && !voyage.isComplete {
                    Text("This watch is open. Further entries may change the reading.")
                        .font(.footnote).foregroundStyle(WakeInk.muted)
                }
            }
            .padding(16).background(WakeInk.surface, in: RoundedRectangle(cornerRadius: WakeInk.corner))
        }
        .foregroundStyle(WakeInk.navy)
    }

    private func metricChoice(_ option: WakeHistoryMeasure) -> some View {
        let selected = option == lens.measure
        return Button {
            lens.measure = option
        } label: {
            HStack(spacing: 7) {
                if selected { Image(systemName: "checkmark") }
                Text(option.rawValue).font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: WakeInk.touch)
            .foregroundStyle(selected ? WakeInk.onAccent : WakeInk.navy)
            .background(selected ? WakeInk.teal : WakeInk.surface, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(option == .reserve ? "analysis.reserve" : "analysis.mood")
    }
}

enum WakeInstrumentRoute: Hashable {
    case projection, history

    @ViewBuilder func destination() -> some View {
        switch self {
        case .projection: WakeReserveProjectionScreen().navigationTitle("Forecast")
        case .history: WakeWatchAnalysisScreen().navigationTitle("Analysis")
        }
    }
}

extension View {
    func registerWatchInstruments() -> some View {
        navigationDestination(for: WakeInstrumentRoute.self) { route in
            route.destination()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
        }
    }
}
