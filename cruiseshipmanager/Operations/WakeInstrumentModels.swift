import Foundation
import Combine

/// Presentation state is transient; every projection reuses the active voyage or a preview of it.
@MainActor
final class WakeProjectionModel: ObservableObject {
    @Published private(set) var allowance = 0
    @Published var inspected: Int?

    func adjustAllowance(_ change: Int) {
        allowance = min(1_000, max(0, allowance + change))
    }

    func index(in samples: [WakePlotSample]) -> Int {
        min(max(0, inspected ?? samples.count - 1), max(0, samples.count - 1))
    }
}

@MainActor
final class WakeHistoryLens: ObservableObject {
    @Published var measure = WakeHistoryMeasure.reserve
    @Published var inspected: Int?

    func index(in readings: [WakeDailyReading]) -> Int {
        min(max(0, inspected ?? readings.count - 1), max(0, readings.count - 1))
    }
}

enum WakeProjectionPlan: Hashable {
    case active
    case preset(WakeServicePreset)
    case saved

    var title: String {
        switch self {
        case .active: "Posted assignments"
        case .preset(let strategy): strategy.title
        case .saved: "Saved assignments"
        }
    }

    @MainActor
    func preview(in ledger: WakeLedgerStore) -> WakeVoyage {
        switch self {
        case .active: ledger.active
        case .preset(let strategy): ledger.preview(strategy)
        case .saved: ledger.savedPlanPreview ?? ledger.active
        }
    }

    @MainActor
    func apply(to ledger: WakeLedgerStore) -> Bool {
        switch self {
        case .active: false
        case .preset(let strategy): ledger.applyPreset(strategy)
        case .saved: ledger.applySavedPlan()
        }
    }
}
