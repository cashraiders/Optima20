import Foundation

enum WakePlanningPriority: String, CaseIterable, Identifiable {
    case reserve = "Preserve reserve"
    case service = "Average service"
    case weakest = "Weakest station"

    var id: Self { self }

    var explanation: String {
        switch self {
        case .reserve: "Pace spending across the remaining days. Stop buying supplies when average coverage reaches 82% and every station reaches 65%."
        case .service: "Give the next unit to the station that gains the most coverage. Crew assignments come before supplies."
        case .weakest: "Give the next unit to the station that improves the lowest coverage levels first."
        }
    }
}

struct WakePlanningLimits: Equatable {
    let crew: Int
    let allowance: Int

    init(crew: Int, allowance: Int) {
        self.crew = max(0, min(28, crew))
        let bounded = max(0, min(4_000, allowance))
        self.allowance = bounded - bounded % 50
    }

    func admits(_ voyage: WakeVoyage) -> Bool {
        voyage.allocatedCrew <= crew && voyage.plannedSpend <= allowance
    }
}

struct WakeProjectedWatch: Identifiable {
    let day: Int
    let window: String
    let cost: Int
    let closingReserve: Int
    let mood: Int
    let weakest: WakeDepartment
    let handoverStrain: Int
    var id: Int { day }
}

struct WakePlanningOption: Identifiable {
    enum Source: String { case current = "Posted", proposed = "Recommended", alternative = "Alternative" }

    let source: Source
    let priority: WakePlanningPriority?
    let preview: WakeVoyage
    let outlook: [WakeProjectedWatch]
    var id: Source { source }
    var title: String { priority?.rawValue ?? "Current assignments" }

    init(source: Source, priority: WakePlanningPriority?, preview: WakeVoyage) {
        self.source = source
        self.priority = priority
        self.preview = preview
        var forecastVoyage = preview
        var days: [WakeProjectedWatch] = []
        if !preview.isComplete {
            for watch in preview.day...preview.days {
                forecastVoyage.day = watch
                let forecast = forecastVoyage.forecast
                forecastVoyage.projectDay(forecast)
                days.append(WakeProjectedWatch(day: watch, window: forecast.serviceWindow, cost: forecast.charge,
                                               closingReserve: forecast.reserveAfterClose, mood: forecast.moodAfterClose,
                                               weakest: forecast.weakest,
                                               handoverStrain: forecastVoyage.carryover(for: forecast.weakest)))
            }
        }
        outlook = days
    }
}

/// A marginal-allocation worksheet. Five stations compete for each whole crew slot, then for each $50 allowance.
/// The recommendation is a deterministic feasible plan. Crew-first ordering is part of the strategy.
enum WakeServicePlanner {
    static func compare(_ voyage: WakeVoyage, limits: WakePlanningLimits,
                        priority: WakePlanningPriority) -> [WakePlanningOption] {
        let alternative: WakePlanningPriority = priority == .reserve ? .service : .reserve
        return [
            WakePlanningOption(source: .current, priority: nil, preview: voyage),
            WakePlanningOption(source: .proposed, priority: priority, preview: assign(voyage, limits: limits, priority: priority)),
            WakePlanningOption(source: .alternative, priority: alternative, preview: assign(voyage, limits: limits, priority: alternative))
        ]
    }

    private static func assign(_ base: WakeVoyage, limits: WakePlanningLimits, priority: WakePlanningPriority) -> WakeVoyage {
        guard !base.isComplete else { return base }
        let stations = WakeDepartment.allCases
        let targetPlans = base.demandProfile.allocations
        let targets = stations.map { targetPlans[$0] ?? $0.openingAllocation }
        let strain = stations.map { 1 - 0.06 * Double(base.carryover(for: $0)) }
        var plan = Array(repeating: WakeAllocation(crew: 0, budget: 0), count: stations.count)
        var coverage = Array(repeating: 0.0, count: stations.count)
        let available = priority == .reserve
            ? max(0, base.cash / max(1, base.days - base.day + 1) - base.settlement().extra)
            : base.cash
        let increments = min(available, limits.allowance) / 50

        func distribute(_ units: Int, staff: Bool) {
            for _ in 0..<units {
                if !staff && priority == .reserve && (coverage.min() ?? 0) >= 0.65
                    && coverage.reduce(0, +) / Double(stations.count) >= 0.82 { break }
                var best: (index: Int, allocation: WakeAllocation, levels: [Double], sorted: [Double], sum: Double)?
                for index in stations.indices {
                    var candidate = plan[index]
                    if staff { candidate.crew += 1 } else { candidate.budget += 50 }
                    let target = targets[index]
                    if candidate.crew > target.crew || candidate.budget > target.budget { continue }
                    // Every generated plan fits cash; no fractional supply haircut is required during this search.
                    let level = WakeBaselineCoverage.ratio(crew: candidate.crew, targetCrew: target.crew,
                                                           allowance: candidate.budget, targetAllowance: target.budget,
                                                           reserve: 1, plannedTotal: 1) * strain[index]
                    if level <= coverage[index] { continue }
                    var levels = coverage
                    levels[index] = level
                    let sorted = levels.sorted()
                    let sum = levels.reduce(0, +)
                    if let previous = best {
                        if priority == .service && abs(sum - previous.sum) > 1e-10 {
                            if sum < previous.sum { continue }
                        } else {
                            let different = sorted.indices.first { abs(sorted[$0] - previous.sorted[$0]) > 1e-10 }
                            guard let different, sorted[different] > previous.sorted[different] else { continue }
                        }
                    }
                    best = (index, candidate, levels, sorted, sum)
                }
                guard let best else { break }
                plan[best.index] = best.allocation
                coverage = best.levels
            }
        }
        distribute(limits.crew, staff: true)
        distribute(increments, staff: false)
        var preview = base
        preview.allocations = Dictionary(uniqueKeysWithValues: zip(stations, plan))
        return preview
    }
}
