import SwiftUI

struct MarketStress: View {
    @Binding var station: MarketStation
    let voyage: WakeVoyage
    @State private var tolerance = RetailTolerance.stable
    @State private var minimum = 50
    @State private var options: [RetailScenarios]?
    @State private var message = ""

    var body: some View {
        let desk = RetailRiskDesk(station, voyage: voyage)
        let current = RetailScenarios.evaluate(station, audience: desk.audiences, label: "Draft")
        TradePanel {
            limits()
            stress(current)
            if let options { suggestions(options, desk: desk, current: current) }
            else { ProgressView("Comparing supplier contracts") }
        }.navigationTitle("Risk review").task {
            let comparison = Task.detached(priority: .userInitiated) { desk.frontier() }
            options = await comparison.value
        }
    }

    private func limits() -> some View {
        Section {
            Picker("Objective", selection: $tolerance) {
                ForEach(RetailTolerance.allCases, id: \.self) { Text($0.rawValue) }
            }
            Stepper("Satisfaction ≥ \(minimum)%", value: $minimum, in: 0...100, step: 5)
        } footer: {
            Text("Tests 27 combinations of supplier, price and order limit for today. Weights quiet and crowded traffic at 25% each and expected traffic at 50%.")
        }
    }

    private func stress(_ trial: RetailScenarios) -> some View {
        Section("Draft risk") {
            LabeledContent("Expected profit", value: "$\(trial.weightedProfit())")
            LabeledContent("Chance of loss", value: "\(trial.lossProbability())%")
            Text(trial.report()).font(.footnote).foregroundStyle(WakeInk.muted)
            ForEach(Array(trial.runs.indices), id: \.self) { i in
                pressure(trial.runs[i], name: RetailTraffic.allCases[i].rawValue)
            }
        }
    }

    private func pressure(_ run: MarketDay, name: String) -> some View {
        DisclosureGroup("\(name) · $\(run.tally.profit()) result") {
            LabeledContent("Closing cash", value: "$\(run.stores.cash)")
            LabeledContent("Largest product share", value: "\(run.tally.concentration())%")
            Text(run.tally.operatingLeverage()).font(.footnote)
        }
    }

    private func suggestions(_ offers: [RetailScenarios], desk: RetailRiskDesk, current: RetailScenarios) -> some View {
        let list = desk.shortlist(offers, tolerance: tolerance, floor: minimum)
        return Section {
            if !message.isEmpty { Text(message).foregroundStyle(WakeInk.teal) }
            if list.isEmpty { Text(desk.cashGap(in: offers, floor: minimum)) }
            ForEach(list.prefix(6)) { offer in alternative(offer, current: current) }
        } header: { Text("Qualified alternatives") } footer: {
            Text("Excludes overdrafts and plans beaten on profit, downside, service and cash. Prices are rounded from list. Applying a suggestion changes your draft.")
        }
    }

    private func alternative(_ offer: RetailScenarios, current: RetailScenarios) -> some View {
        Button {
            station.plan = offer.plan
            message = "Applied " + offer.label
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(offer.label).font(.headline)
                Text("$\(offer.downside()) worst profit · \(offer.minimumService())% minimum satisfaction")
                Text(offer.change(from: current)).font(.footnote)
            }
        }.disabled(offer.plan == station.plan)
    }
}
