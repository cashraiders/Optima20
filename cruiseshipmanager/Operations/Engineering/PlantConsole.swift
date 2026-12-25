import SwiftUI

struct PlantConsole: View {
    @Binding var station: PlantStation
    let voyage: WakeVoyage

    var body: some View {
        let balance = station.evaluate(voyage)
        let findings = PlantAdvisory.evaluate(station: station, balance: balance)
        List {
            Section {
                VStack(alignment: .leading, spacing: 9) {
                    Text("ENGINEERING WATCH  /  DAY " + String(voyage.day)).font(WakeInk.instrument).foregroundStyle(WakeInk.teal)
                    Text(balance.context.alongside ? "Berth services available" : (balance.context.portCall ? "At anchor · shipboard supply" : "At sea · shipboard supply")).font(WakeInk.deckTitle)
                    Text("\(balance.fuel.miles) nm projected · \(balance.gridUtilisation())% of electrical demand served")
                        .foregroundStyle(WakeInk.muted)
                }.padding(.vertical, 6)
            }.listRowBackground(WakeInk.surface)
            if !findings.isEmpty {
                Section("Watch advisories") {
                    ForEach(findings) { finding in
                        NavigationLink { destination(finding.area) } label: { advisory(finding) }
                    }
                }
            }
            Section("Plant desks") {
                ForEach(PlantArea.allCases) { area in
                    NavigationLink { destination(area) } label: {
                        Label(area.rawValue, systemImage: area.symbol).frame(minHeight: 34)
                    }.accessibilityIdentifier("plant.area." + area.rawValue)
                }
            }
            expenseSheet(balance)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(WakeInk.paper)
        .tint(WakeInk.orange)
    }

    private func advisory(_ item: PlantAdvisory) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(item.title, systemImage: item.level > 1 ? "exclamationmark.triangle" : "info.circle")
                .font(.headline).foregroundStyle(item.level > 1 ? WakeInk.orange : WakeInk.teal)
            Text(item.detail).font(.footnote).foregroundStyle(WakeInk.muted)
        }.padding(.vertical, 4)
    }

    @ViewBuilder private func destination(_ area: PlantArea) -> some View {
        switch area {
        case .switchboard: PlantPowerDesk(station: $station, voyage: voyage)
        case .bunker: PlantFuelDesk(station: $station, voyage: voyage)
        case .water: PlantWaterDesk(station: $station, voyage: voyage)
        case .climate: PlantClimateDesk(station: $station, voyage: voyage)
        case .bay: PlantMaintenanceDesk(station: $station, voyage: voyage)
        case .environment: PlantWasteDesk(station: $station, voyage: voyage)
        case .planning: PlantForecastDesk(station: $station, voyage: voyage)
        case .journal: PlantMeterBook(station: station, voyage: voyage)
        }
    }

    private func expenseSheet(_ balance: PlantDayBalance) -> some View {
        Section {
            ForEach(PlantExpense.allCases.filter { (balance.costs[$0] ?? 0) > 0 }) { category in
                PlantReading(category.rawValue, value: PlantFormat.cash(balance.costs[category] ?? 0))
            }
            PlantReading("Engineering quote", value: PlantFormat.cash(balance.charge()))
        } header: { Text("Watch expenses") } footer: {
            Text("Simulation tariffs are capped at $180 per watch. The bridge settles the available reserve when the day closes.")
        }
    }
}

enum PlantFormat {
    static func volume(_ number: Int, _ unit: String) -> String { number.formatted(.number.locale(Locale(identifier: "en_US"))) + " " + unit }
    static func cash(_ number: Int) -> String { number.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")).precision(.fractionLength(0))) }
    static func decimal(_ value: Double, _ unit: String) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US")).precision(.fractionLength(1))) + " " + unit
    }
}

struct PlantReading: View {
    let title: String, value: String
    init(_ title: String, value: String) { self.title = title; self.value = value }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(title); Spacer(); Text(value).fontWeight(.semibold).fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).foregroundStyle(WakeInk.muted)
                Text(value).fontWeight(.semibold)
            }
        }.monospacedDigit().accessibilityElement(children: .combine)
    }
}

extension View {
    func plantDeskStyle(_ title: String) -> some View {
        listStyle(.insetGrouped).scrollContentBackground(.hidden).background(WakeInk.paper)
            .tint(WakeInk.orange).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
