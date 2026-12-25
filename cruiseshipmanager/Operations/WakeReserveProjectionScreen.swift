import SwiftUI

struct WakeReserveProjectionScreen: View {
    @EnvironmentObject private var ledger: WakeLedgerStore
    @StateObject private var model = WakeProjectionModel()
    @State private var strategy: WakeProjectionPlan = .active
    @State private var projection: (source: WakeVoyage, points: [WakePlotSample])?

    var body: some View {
        let voyage = strategy.preview(in: ledger)
        WakePaperScroll {
            VStack(alignment: .leading, spacing: 7) {
                WakeFolioMark(title: "Service plan  /  \(voyage.name)")
                Text("Reserve projection").font(WakeInk.deckTitle).accessibilityAddTraits(.isHeader)
                Text(voyage.isComplete ? "The passage has closed at the recorded reserve." : "Estimate what will remain if you keep today’s assignments through arrival.")
                    .font(.subheadline).foregroundStyle(WakeInk.muted)
            }
            if let projection, projection.source == voyage {
                graph(WakePlotLedger.applyingContingency(model.allowance, to: projection.points), voyage: voyage)
            } else {
                ProgressView("Projecting the passage").frame(maxWidth: .infinity, minHeight: 235)
            }
            if !voyage.isComplete {
                contingency
                WakeStrategySheet(strategy: $strategy)
            }
        }
        .foregroundStyle(WakeInk.navy)
        .task(id: voyage) {
            guard projection?.source != voyage else { return }
            let work = Task.detached(priority: .userInitiated) {
                WakePlotLedger.reserveLine(aboard: voyage, allowance: 0)
            }
            let points = await withTaskCancellationHandler(operation: { await work.value }, onCancel: { work.cancel() })
            if !Task.isCancelled { projection = (voyage, points) }
        }
    }

    private func graph(_ samples: [WakePlotSample], voyage: WakeVoyage) -> some View {
        let index = model.index(in: samples)
        let sample = samples[index]
        return VStack(alignment: .leading, spacing: 9) {
            Text("\(sample.caption) · \(WakeWorkingFormat.dollars(sample.amount))")
                .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                .foregroundStyle(WakeInk.orange)
                .accessibilityIdentifier("instrument.reading")
            WakeTraceAdapter(points: samples, index: index, metric: "Projected reserve") { model.inspected = $0 }
                .frame(height: 154)
            WakeTraceStepper(caption: index == 0 ? "Current reserve" : "After day \(voyage.day + index - 1)",
                             index: index, count: samples.count) { model.inspected = $0 }
            Text("Solid · with contingency     Dashed · posted costs")
                .font(.caption).foregroundStyle(WakeInk.muted)
        }
    }

    private var contingency: some View {
        VStack(alignment: .leading, spacing: 9) {
            WakeFolioMark(title: "Daily contingency")
            HStack(spacing: 10) {
                Text(WakeWorkingFormat.dollars(model.allowance))
                    .font(.system(.title, design: .rounded, weight: .semibold)).monospacedDigit()
                Spacer()
                adjust(-100, symbol: "minus", enabled: model.allowance > 0)
                adjust(100, symbol: "plus", enabled: model.allowance < 1_000)
            }
            Text("Each $100 step allows for additional daily incident costs. This estimate does not charge the reserve.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
        .padding(15)
        .background(WakeInk.tint, in: RoundedRectangle(cornerRadius: WakeInk.buttonRadius))
    }

    private func adjust(_ amount: Int, symbol: String, enabled: Bool) -> some View {
        Button { model.adjustAllowance(amount) } label: {
            Image(systemName: symbol)
                .frame(width: WakeInk.touch, height: WakeInk.touch)
                .foregroundStyle(enabled ? WakeInk.navy : WakeInk.muted.opacity(0.55))
                .background(WakeInk.surface, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(amount > 0 ? "Add one hundred dollars to daily contingency" : "Remove one hundred dollars from daily contingency")
        .accessibilityIdentifier(amount > 0 ? "projection.more" : "projection.less")
    }
}
