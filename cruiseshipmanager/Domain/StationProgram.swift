import Foundation

/// A station starts only when its first order is posted. Outcome and close read the same
/// opening snapshot so a change in settlement order cannot affect another department.
protocol StationProgram: Codable, Equatable {
    static func initial(_ voyage: WakeVoyage) -> Self
    func validate(for voyage: WakeVoyage) throws
    func outcome(for voyage: WakeVoyage) -> StationOutcome
    mutating func close(_ voyage: WakeVoyage)
}

struct StationOutcome: Codable, Equatable {
    let cost: Int
    let mood: Int
    let summary: String
}
