import Foundation

/// A ledger coordinate and an optional reference on the same axis.
struct WakePlotSample: Equatable {
    let caption: String
    let amount: Int
    var reference: Int?
}

struct WakeDailyReading: Equatable {
    let day: Int
    let reserve: Int
    let mood: Int
    let outlay: Int
    let responses: Int
}

enum WakeHistoryMeasure: String, CaseIterable {
    case reserve = "Reserve"
    case mood = "Mood"
}

/// Derives both instruments from the same authoritative voyage used to close watches.
/// The contingency projection holds the daily service plan constant and stops at zero.
/// Historical readings reverse the stored, already-clamped deltas to reconstruct opening balances.
enum WakePlotLedger {
    static func reserveLine(aboard voyage: WakeVoyage, allowance: Int) -> [WakePlotSample] {
        let remaining = voyage.isComplete ? 0 : max(0, voyage.days - voyage.day + 1)
        let balances = (voyage.runningOffices || voyage.charter?.calendar.orders.isEmpty == false) ? DispatchHorizon(source: voyage).calculate().map(\.balance)
            : (0..<remaining).map { max(0, voyage.cash - ($0 + 1) * voyage.plannedSpend) }
        let line = ([voyage.cash] + balances).enumerated().map { offset, balance in
            WakePlotSample(caption: offset == 0 ? "Now" : "Day \(voyage.day + offset - 1)",
                           amount: balance, reference: balance)
        }
        return applyingContingency(allowance, to: line)
    }

    /// Once the reserve is exhausted, later charges cannot raise it. A constant
    /// contingency can therefore be superimposed without replaying the simulation.
    static func applyingContingency(_ allowance: Int, to line: [WakePlotSample]) -> [WakePlotSample] {
        guard allowance > 0 else { return line }
        let daily = min(allowance, line.first?.amount ?? 0)
        return line.enumerated().map { offset, sample in
            let reference = sample.reference ?? sample.amount
            return WakePlotSample(caption: sample.caption, amount: max(0, reference - offset * daily), reference: reference)
        }
    }

    static func recordedDays(aboard voyage: WakeVoyage) -> [WakeDailyReading] {
        let deltas = Dictionary(grouping: voyage.history, by: \.day)
        var reserve = voyage.cash - voyage.history.reduce(0) { $0 + $1.cashDelta }
        var mood = voyage.mood - voyage.history.reduce(0) { $0 + $1.moodDelta }
        return (1...max(1, voyage.day)).map { day in
            let entries = deltas[day] ?? []
            let cashChange = entries.reduce(0) { $0 + $1.cashDelta }
            reserve += cashChange
            mood += entries.reduce(0) { $0 + $1.moodDelta }
            return WakeDailyReading(day: day, reserve: reserve, mood: mood,
                                    outlay: entries.reduce(0) { $0 + max(0, -$1.cashDelta) },
                                    responses: entries.filter { $0.kind == .incident }.count)
        }
    }

    static func historyLine(_ readings: [WakeDailyReading], measure: WakeHistoryMeasure) -> [WakePlotSample] {
        readings.map { WakePlotSample(caption: "Day \($0.day)", amount: measure == .mood ? $0.mood : $0.reserve) }
    }
}
