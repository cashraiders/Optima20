import Foundation

enum GalleySequence: String, Codable, CaseIterable, Identifiable {
    case main = "Main dish first", alternate = "Alternative first", quick = "Shortest batch first"
    var id: Self { self }
    func order(_ jobs: [(GalleyDish, Int)]) -> [(GalleyDish, Int)] {
        switch self {
        case .main: jobs
        case .alternate: Array(jobs.reversed())
        case .quick: jobs.sorted { ($0.0.batchMinutes, $0.0.rawValue) < ($1.0.batchMinutes, $1.0.rawValue) }
        }
    }
}

enum GalleyFinish: String, Codable, CaseIterable, Identifiable {
    case standard = "Standard pass", sampled = "Taste each dish", checked = "Taste every batch"
    var id: Self { self }
    func serviceMinutes(pans: Int) -> Int {
        guard pans > 0 else { return 0 }
        switch self { case .standard: return 0; case .sampled: return 2; case .checked: return 2 * pans }
    }
}

struct GalleyCookPlan: Codable, Equatable {
    var lead = 60
    var roomHands = 2
    var priority: GalleySequence = .main
    var finish: GalleyFinish = .sampled
    var extraLine: GalleyRig?

    func isValid() -> Bool { (30...90).contains(lead) && lead.isMultiple(of: 5) && (0...4).contains(roomHands) }

    func roomStaff(from crew: Int) -> Int { min(max(0, crew), roomHands) }

    func laborMinutes(crew: Int) -> Int { (max(0, crew) - roomStaff(from: crew)) * lead }

    func machineMinutes(at rig: GalleyRig) -> Int {
        let lanes = (rig == .hob ? 2 : 1) + (extraLine == rig ? 1 : 0)
        return lanes * lead
    }

    func startup(at meal: GalleyMeal) -> Int { meal.clock - lead }

    func equipmentCharge() -> Int {
        let warmup = max(0, lead - 45) / 5
        return warmup + (extraLine == nil ? 0 : 7)
    }

    func laborCost(of dish: GalleyDish, pans: Int) -> Int {
        let activeMinutes = dish.rig == .oven ? max(2, dish.batchMinutes / 2) : dish.batchMinutes
        return activeMinutes * pans + finish.serviceMinutes(pans: pans)
    }

    func capacity(for dish: GalleyDish, proposed: Int, labor: Int, machine: Int) -> Int {
        let maxPans = max(0, min(proposed, machine / dish.batchMinutes))
        for pans in stride(from: maxPans, through: 0, by: -1) where laborCost(of: dish, pans: pans) <= labor { return pans }
        return 0
    }
}

struct GalleyRun: Identifiable {
    let dish: GalleyDish
    let requested: Int
    let prepared: Int
    let missing: [GalleyFood: Int]
    let equipmentShort: Int
    let laborShort: Int
    let activeMinutes: Int
    var id: GalleyDish { dish }

    func bottleneck() -> String {
        if prepared == requested { return "On schedule" }
        if let ingredient = GalleyFood.allCases.first(where: { (missing[$0] ?? 0) > 0 }) { return ingredient.rawValue + " short" }
        if equipmentShort > 0 { return dish.rig.rawValue + " capacity" }
        return "Kitchen labor"
    }
}

struct GalleyKitchen {
    let plan: GalleyCookPlan
    var hands: Int
    var equipment: [GalleyRig: Int]
    var runs: [GalleyRun] = []

    init(plan: GalleyCookPlan, crew: Int) {
        self.plan = plan
        self.hands = plan.laborMinutes(crew: crew)
        self.equipment = Dictionary(uniqueKeysWithValues: GalleyRig.allCases.map { ($0, plan.machineMinutes(at: $0)) })
    }

    mutating func cook(_ dish: GalleyDish, pans: Int, on day: Int, pantry: inout GalleyPantry) {
        let stock = pantry.inventory(on: day)
        let available = dish.possiblePans(using: stock)
        let machine = equipment[dish.rig, default: 0]
        let needed = min(available, pans)
        let hardwareLimit = min(needed, machine / dish.batchMinutes)
        let fit = plan.capacity(for: dish, proposed: needed, labor: hands, machine: machine)
        let completed = pantry.issue(dish, pans: fit, day: day)
        let laborUsed = plan.laborCost(of: dish, pans: completed)
        hands -= laborUsed
        equipment[dish.rig, default: 0] -= completed * dish.batchMinutes
        runs.append(.init(dish: dish, requested: pans, prepared: completed,
                          missing: dish.missingUnits(for: pans, using: stock), equipmentShort: needed - hardwareLimit,
                          laborShort: hardwareLimit - completed, activeMinutes: laborUsed))
    }

    mutating func execute(card: GalleyMenuCard, covers: Int, day: Int, pantry: inout GalleyPantry) {
        for (dish, pans) in plan.priority.order(card.cookList(for: covers)) {
            cook(dish, pans: pans, on: day, pantry: &pantry)
        }
    }

    func portionsCooked(for dish: GalleyDish) -> Int {
        (runs.first { $0.dish == dish }?.prepared ?? 0) * 8
    }

    func servings(card: GalleyMenuCard, seated: Int) -> [(GalleyDish, Int)] {
        card.platedSplit(for: seated).map { ($0.0, min($0.1, portionsCooked(for: $0.0))) }
    }

    func sparePortions(served: Int) -> Int { max(0, runs.reduce(0) { $0 + $1.prepared * 8 } - served) }

    func busiestRig() -> GalleyRig? {
        let active = GalleyRig.allCases.filter { plan.machineMinutes(at: $0) > equipment[$0, default: 0] }
        return active.max { left, right in
            Double(plan.machineMinutes(at: left) - equipment[left, default: 0]) / Double(plan.machineMinutes(at: left)) <
            Double(plan.machineMinutes(at: right) - equipment[right, default: 0]) / Double(plan.machineMinutes(at: right))
        }
    }
}
