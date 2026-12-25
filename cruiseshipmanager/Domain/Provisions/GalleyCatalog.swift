import Foundation

enum GalleyMeal: String, Codable, CaseIterable, Identifiable {
    case breakfast = "Breakfast", lunch = "Lunch", supper = "Supper"
    var id: Self { self }
    var clock: Int { switch self { case .breakfast: 450; case .lunch: 750; case .supper: 1110 } }
}

enum GalleyZone: String, Codable, CaseIterable, Identifiable {
    case dry = "Dry locker", cold = "Chiller", frozen = "Freezer"
    var id: Self { self }
    var capacity: Int { switch self { case .dry: 145; case .cold: 120; case .frozen: 65 } }
}

enum GalleyFood: String, Codable, CaseIterable, Identifiable {
    case rice = "Rice", oats = "Oats", beans = "Pulses", greens = "Garden greens"
    case fish = "Whitefish", eggs = "Eggs", fruit = "Orchard fruit", dairy = "Cultured dairy"
    var id: Self { self }
    var home: GalleyZone {
        switch self { case .rice, .oats, .beans: .dry; default: .cold }
    }
    var shelfDays: Int {
        switch self { case .rice, .oats, .beans: 8; case .fish: 2; case .greens: 3; case .dairy: 4; case .eggs, .fruit: 5 }
    }
    var casePrice: Int {
        switch self { case .rice, .oats: 5; case .beans, .greens: 7; case .fruit, .eggs: 8; case .dairy: 9; case .fish: 13 }
    }
    var canFreeze: Bool { self == .fish || self == .greens || self == .fruit }
}

enum GalleyRig: String, Codable, CaseIterable, Identifiable {
    case hob = "Range", oven = "Oven", bench = "Cold bench"
    var id: Self { self }
}

enum GalleyDiet: String, Codable, CaseIterable, Identifiable {
    case all = "Any dish", plant = "Plant-based", dairyFree = "Dairy-free"
    var id: Self { self }
}

enum GalleyDish: String, Codable, CaseIterable, Identifiable {
    case porridge = "Orchard porridge", eggs = "Herb egg bake", yogurt = "Fruit and yogurt", oatcakes = "Toasted oatcakes"
    case broth = "Garden rice broth", salad = "Bean and herb salad", bowls = "Whitefish rice bowl", frittata = "Garden frittata"
    case pilaf = "Pulse pilaf", roast = "Baked whitefish", gratin = "Greens gratin", stew = "Bean and leaf stew"
    var id: Self { self }
    var meal: GalleyMeal {
        switch self {
        case .porridge, .eggs, .yogurt, .oatcakes: .breakfast
        case .broth, .salad, .bowls, .frittata: .lunch
        default: .supper
        }
    }
    var rig: GalleyRig {
        switch self {
        case .yogurt, .salad: .bench
        case .eggs, .oatcakes, .frittata, .roast, .gratin: .oven
        default: .hob
        }
    }
    /// One pan feeds eight covers. Stock is counted in ingredient units per pan.
    var ingredients: [GalleyFood: Int] {
        switch self {
        case .porridge: [.oats:1,.fruit:1]
        case .eggs: [.eggs:2,.greens:1]
        case .yogurt: [.dairy:1,.fruit:1]
        case .oatcakes: [.oats:2]
        case .broth: [.rice:1,.greens:1]
        case .salad: [.beans:1,.greens:1]
        case .bowls: [.fish:1,.rice:1]
        case .frittata: [.eggs:2,.greens:1]
        case .pilaf: [.rice:1,.beans:1]
        case .roast: [.fish:1,.greens:1]
        case .gratin: [.dairy:1,.greens:2]
        case .stew: [.beans:2,.greens:1]
        }
    }
    var batchMinutes: Int {
        switch self {
        case .salad, .yogurt: 5
        case .porridge, .broth, .bowls: 8
        case .eggs, .oatcakes, .frittata, .pilaf: 10
        case .roast, .gratin, .stew: 12
        }
    }

    func suits(_ diet: GalleyDiet) -> Bool {
        switch diet {
        case .all: true
        case .dairyFree: ingredients[.dairy] == nil
        case .plant: ingredients[.fish] == nil && ingredients[.eggs] == nil && ingredients[.dairy] == nil
        }
    }

    static func choices(for meal: GalleyMeal, diet: GalleyDiet = .all) -> [Self] {
        allCases.filter { $0.meal == meal && $0.suits(diet) }
    }

    func units(for pans: Int) -> [GalleyFood: Int] {
        ingredients.mapValues { $0 * max(0, pans) }
    }

    func possiblePans(using stock: [GalleyFood: Int]) -> Int {
        ingredients.map { (stock[$0.key] ?? 0) / $0.value }.min() ?? 0
    }

    func missingUnits(for pans: Int, using stock: [GalleyFood: Int]) -> [GalleyFood: Int] {
        units(for: pans).reduce(into: [:]) { missing, pair in
            let short = pair.value - stock[pair.key, default: 0]
            if short > 0 { missing[pair.key] = short }
        }
    }

    func ingredientLine() -> String {
        GalleyFood.allCases.compactMap { food in ingredients[food].map { "\($0) × \(food.rawValue.lowercased())" } }
            .joined(separator: " + ")
    }
}

enum GalleyClock {
    static func time(_ minute: Int) -> String {
        let clock = min(1439, max(0, minute))
        return String(format: "%02d:%02d", clock / 60, clock % 60)
    }

    static func batches(_ covers: Int) -> Int { (max(0, covers) + 7) / 8 }
}
