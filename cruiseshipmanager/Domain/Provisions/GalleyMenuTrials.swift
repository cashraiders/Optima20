import Foundation

enum GalleyMenuAim: String, CaseIterable, Identifiable {
    case coverage = "Serve more guests", conserve = "Use expiring stock", inclusive = "Cover plant requests"
    var id: Self { self }

    func prefers(_ candidate: GalleyTrialMeasure, over previous: GalleyTrialMeasure) -> Bool {
        switch self {
        case .coverage:
            return (-candidate.served, candidate.plateWaste, candidate.stockWaste) < (-previous.served, previous.plateWaste, previous.stockWaste)
        case .conserve:
            return (candidate.stockWaste, -candidate.served, candidate.plateWaste) < (previous.stockWaste, -previous.served, previous.plateWaste)
        case .inclusive:
            return (candidate.plantShort, -candidate.served, candidate.plateWaste) < (previous.plantShort, -previous.served, previous.plateWaste)
        }
    }
}

struct GalleyTrialMeasure {
    let served: Int
    let plantShort: Int
    let stockWaste: Int
    let plateWaste: Int

    init(_ watch: GalleyWatchRun) {
        served = watch.receipt.served
        plantShort = watch.tickets.reduce(0) { $0 + $1.plantGap() }
        stockWaste = watch.receipt.stockWaste
        plateWaste = watch.receipt.plateWaste
    }
}

struct GalleyMenuTrial {
    let reference: GalleyStation
    var original: [GalleyMeal: GalleyMenuCard] { reference.menus }
    let proposed: [GalleyMeal: GalleyMenuCard]
    let before: GalleyTrialMeasure
    let after: GalleyTrialMeasure

    func changes() -> [GalleyMeal] { GalleyMeal.allCases.filter { original[$0] != proposed[$0] } }
}

extension GalleyStation {
    /// Evaluate one service at a time in meal order. Ties retain the current dish.
    func rehearseMenus(aim: GalleyMenuAim, voyage: WakeVoyage) -> GalleyMenuTrial {
        let baseline = GalleyTrialMeasure(preview(voyage))
        var draft = self
        var best = baseline
        let minCovers = (baseline.served * 9 + 9) / 10
        for meal in GalleyMeal.allCases {
            let starting = draft.card(meal)
            var winner = starting
            for dish in GalleyDish.choices(for: meal) where dish != starting.main {
                var choice = starting
                choice.chooseMain(dish)
                draft.menus[meal] = choice
                let measure = GalleyTrialMeasure(draft.preview(voyage))
                if measure.served >= minCovers, aim.prefers(measure, over: best) {
                    winner = choice
                    best = measure
                }
            }
            draft.menus[meal] = winner
        }
        return .init(reference: self, proposed: draft.menus, before: baseline, after: best)
    }

    mutating func adoptMenuTrial(_ trial: GalleyMenuTrial) -> Bool {
        guard self == trial.reference, !trial.changes().isEmpty,
              GalleyMeal.allCases.allSatisfy({ trial.proposed[$0]?.isValid() == true && trial.proposed[$0]?.meal == $0 }) else { return false }
        menus = trial.proposed
        return true
    }
}
