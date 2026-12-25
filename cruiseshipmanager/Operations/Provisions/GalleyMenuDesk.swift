import SwiftUI

struct GalleyMenuDesk: View {
    @Binding var station: GalleyStation
    let voyage: WakeVoyage
    @State private var meal: GalleyMeal = .lunch
    @State private var diet: GalleyDiet = .all

    var body: some View {
        let card = station.card(meal)
        let covers = GalleyManifest.turnout(for: meal, voyage: voyage, appetite: .expected)
        let stock = station.availableBeforeService(voyage).inventory(on: voyage.day)
        GalleySheet(title: "Menu & recipes") {
            Section { GalleyMealSelector(meal: $meal) }
            menuMix(card)
            portionBreakdown(card, covers: covers)
            recipeBoard(card, stock: stock, covers: covers)
        }
    }

    private func dishSelection(main: Bool) -> Binding<GalleyDish> {
        Binding(get: { main ? station.card(meal).main : station.card(meal).alternative }, set: { dish in
            var card = station.card(meal)
            if main { card.chooseMain(dish) } else { card.chooseAlternative(dish) }
            station.menus[meal] = card
        })
    }

    private func menuMix(_ card: GalleyMenuCard) -> some View {
        Section("Service selection") {
            Picker("Main", selection: dishSelection(main: true)) {
                ForEach(GalleyDish.choices(for: meal)) { Text($0.rawValue).tag($0) }
            }
            Picker("Alternative", selection: dishSelection(main: false)) {
                ForEach(GalleyDish.choices(for: meal)) { Text($0.rawValue).tag($0) }
            }
            Stepper("Alternative share · \(card.alternativePercent)%", value: Binding(
                get: { card.alternativePercent }, set: { station.menus[meal]?.alternativePercent = $0 }), in: 0...75, step: 25)
            Stepper("Reserve pans · \(card.sparePans)", value: Binding(
                get: { card.sparePans }, set: { station.menus[meal]?.sparePans = $0 }), in: 0...3)
            Button("Exchange main and alternative") { station.menus[meal]?.reverseServiceMix() }
        }
    }

    private func portionBreakdown(_ card: GalleyMenuCard, covers: Int) -> some View {
        Section("Expected portions") {
            ForEach(card.platedSplit(for: covers), id: \.0) { dish, count in
                LabeledContent(dish.rawValue, value: "\(count) covers")
            }
            LabeledContent("Plant-based availability", value: "\(card.dietCovers(.plant, covers: covers)) covers")
            LabeledContent("Requested plant-based", value: "\(GalleyManifest.plantRequests(covers: covers, voyage: voyage)) covers")
        }
    }

    private func recipeBoard(_ card: GalleyMenuCard, stock: [GalleyFood:Int], covers: Int) -> some View {
        Section {
            Picker("Show recipes", selection: $diet) {
                ForEach(GalleyDiet.allCases) { Text($0.rawValue).tag($0) }
            }
            ForEach(card.rankReplacements(diet: diet, stock: stock, covers: covers)) { dish in
                recipeChoice(dish, card: card, stock: stock)
            }
        } header: { Text("Recipe book") }
        footer: { Text("Ranked by opening stock shortfall and batch time. The service comparison also accounts for the other two meals.") }
    }

    private func recipeChoice(_ dish: GalleyDish, card: GalleyMenuCard, stock: [GalleyFood:Int]) -> some View {
        let trial = station.compareMenu(dish, voyage: voyage)
        return VStack(alignment: .leading, spacing: 6) {
            Text(dish.rawValue).font(.headline)
            Text(dish.ingredientLine()).font(.footnote).foregroundStyle(WakeInk.muted)
            Text("\(dish.rig.rawValue) · \(dish.batchMinutes) min/pan · stock for \(dish.possiblePans(using: stock)) pans").font(.caption)
            if dish == card.main { Label("Current main", systemImage: "checkmark").font(.caption).foregroundStyle(WakeInk.teal) }
            else { Button("Use as main · \(trial.served) covers across day") { station.menus[meal]?.chooseMain(dish) } }
        }.padding(.vertical, 3)
    }
}

struct GalleyRotationLab: View {
    @Binding var station: GalleyStation
    let voyage: WakeVoyage
    @State private var aim: GalleyMenuAim = .coverage
    @State private var trial: GalleyMenuTrial?
    @State private var result: String?
    var body: some View {
        GalleySheet(title: "Menu rehearsal") {
            Section {
                Picker("Priority", selection: $aim) {
                    ForEach(GalleyMenuAim.allCases) { Text($0.rawValue).tag($0) }
                }.onChange(of: aim) { _, _ in trial = nil; result = nil }
                Button("Compare the day's menus") { trial = station.rehearseMenus(aim: aim, voyage: voyage); result = nil }
            } footer: { Text("Tries alternative mains in service order. A proposal must retain at least 90% of the current served covers.") }
            if let trial { trialReadout(trial); proposedDishes(trial) }
            if let result { Text(result).foregroundStyle(WakeInk.teal) }
        }
    }

    private func trialReadout(_ trial: GalleyMenuTrial) -> some View {
        Section("Current → proposed") {
            LabeledContent("Guests served", value: "\(trial.before.served) → \(trial.after.served)")
            LabeledContent("Plant requests uncovered", value: "\(trial.before.plantShort) → \(trial.after.plantShort)")
            LabeledContent("Stock write-offs", value: "\(trial.before.stockWaste) → \(trial.after.stockWaste) units")
            LabeledContent("Unplated waste", value: "\(trial.before.plateWaste) → \(trial.after.plateWaste) portions")
        }
    }

    private func proposedDishes(_ trial: GalleyMenuTrial) -> some View {
        Section("Recipe amendments") {
            if trial.changes().isEmpty { Text("The current mains already meet this priority as well as the alternatives tested.") }
            ForEach(trial.changes()) { meal in
                VStack(alignment: .leading) {
                    Text(meal.rawValue).font(.headline)
                    Text("\(trial.original[meal]?.main.rawValue ?? "") → \(trial.proposed[meal]?.main.rawValue ?? "")")
                }
            }
            if !trial.changes().isEmpty {
                Button("Use proposed mains") {
                    let applied = station.adoptMenuTrial(trial)
                    result = applied ? "Proposed mains added to this draft." : "The menu changed. Run the comparison again."
                    self.trial = nil
                }
            }
        }
    }
}
