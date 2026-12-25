import SwiftUI
import Charts

struct PlantForecastDesk: View {
    @Binding var station: PlantStation
    let voyage: WakeVoyage
    @State private var strategy = PlantStrategy.posted
    @State private var disruption = PlantContingency.routine
    @State private var receipt: String?

    var body: some View {
        let projection = PlantPassageProjection.run(station, voyage: voyage, strategy: strategy, contingency: disruption)
        List {
            Section("Forward plan") {
                Picker("Operating plan", selection: $strategy) { ForEach(PlantStrategy.allCases) { Text($0.rawValue).tag($0) } }
                Picker("Stress case", selection: $disruption) { ForEach(PlantContingency.allCases) { Text($0.rawValue).tag($0) } }
                Text("Orders remain fixed until consumed. Forecasts include wear, sampled faults, queued work and the next port delivery. Other departments keep today's staffing.")
                    .font(.footnote).foregroundStyle(WakeInk.muted)
            }
            profileSummary(projection)
            strategyReview(projection)
            Section("Watch by watch") {
                ForEach(projection.rows) { row in
                    VStack(alignment: .leading, spacing: 5) {
                        PlantReading("Day \(row.day)", value: "\(row.miles) nm · \(PlantFormat.cash(row.cost))")
                        Text("\(PlantFormat.volume(row.fuel, "L")) fuel · \(row.fresh) m³ water · \(row.servedPercent)% load served")
                            .font(.footnote).foregroundStyle(WakeInk.muted)
                    }
                }
            }
        }.plantDeskStyle("Passage planner")
    }

    private func profileSummary(_ projection: PlantPassageProjection) -> some View {
        Section("Arrival outlook") {
            PlantReading("Quoted engineering costs", value: PlantFormat.cash(projection.projectedOutlay()))
            PlantReading("Lowest fresh tank", value: PlantFormat.volume(projection.minimumFresh() ?? station.water.fresh, "m³"))
            PlantReading("First watch below 95% power", value: projection.firstShortfall().map { "Day " + String($0) } ?? "None")
            PlantReading("First watch at bunker floor", value: projection.lowFuelDay(floor: station.fuel.protectedFuel()).map { "Day " + String($0) } ?? "None")
            PlantReading("Fuel per mile, including hotel", value: projection.fuelPerMile().map { PlantFormat.decimal($0, "L/nm") } ?? "No passage")
            PlantReading("Workshop hours / adverse watches", value: "\(projection.maintenanceHours()) h / \(projection.affectedWatches())")
        }
    }

    @ViewBuilder private func strategyReview(_ selected: PlantPassageProjection) -> some View {
        if strategy != .posted {
            let current = PlantPassageProjection.run(station, voyage: voyage, strategy: .posted, contingency: disruption)
            Section("Compared with current orders") {
                PlantReading("Projected quote", value: "\(PlantFormat.cash(current.projectedOutlay())) → \(PlantFormat.cash(selected.projectedOutlay()))")
                PlantReading("Adverse watches", value: "\(current.affectedWatches()) → \(selected.affectedWatches())")
                if disruption == .routine {
                    Button("Use this plan in draft") {
                        station = strategy.stage(on: station, voyage: voyage)
                        receipt = strategy.rawValue + " applied to draft orders."
                        strategy = .posted
                    }
                } else { Text("Choose Posted conditions to use an operating plan in the draft.").font(.footnote) }
            }
        }
        if let receipt { Text(receipt).font(.footnote).foregroundStyle(WakeInk.teal) }
    }
}

private enum PlantMeter: String, CaseIterable, Identifiable {
    case fuel = "Fuel", water = "Water", charge = "Battery", power = "Load served", temperature = "Cabin temperature"
    var id: Self { self }

    func reading(_ record: PlantWatchRecord) -> Double {
        switch self {
        case .fuel: Double(record.fuel)
        case .water: Double(record.fresh)
        case .charge: Double(record.battery)
        case .power: Double(record.servedPercent)
        case .temperature: Double(record.cabinTenths) / 10
        }
    }
    var unit: String {
        switch self { case .fuel: "L"; case .water: "m³"; case .charge: "kWh"; case .power: "%"; case .temperature: "°C" }
    }
}

struct PlantMeterBook: View {
    let station: PlantStation
    let voyage: WakeVoyage
    @State private var meter = PlantMeter.fuel

    var body: some View {
        List {
            if station.log.isEmpty {
                Section("Opening readings") {
                    Text("The first meter entry is filed when you close an engineering watch.")
                    PlantReading("Fuel / water", value: "\(PlantFormat.volume(station.fuel.litres, "L")) / \(station.water.fresh) m³")
                    PlantReading("Battery", value: PlantFormat.volume(station.grid.batteryKWh, "kWh"))
                }
            } else {
                trendChart()
                journalTotals()
                Section("Closed watches") {
                    ForEach(station.log.reversed()) { entry in
                        NavigationLink { PlantJournalSlip(entry: entry) } label: {
                            PlantReading("Day \(entry.day)", value: PlantFormat.decimal(meter.reading(entry), meter.unit))
                        }
                    }
                }
            }
        }.plantDeskStyle("Meter log")
    }

    private func trendChart() -> some View {
        Section("Closing readings") {
            Picker("Meter", selection: $meter) { ForEach(PlantMeter.allCases) { Text($0.rawValue).tag($0) } }
            Chart(station.log) { day in
                LineMark(x: .value("Day", day.day), y: .value(meter.rawValue, meter.reading(day)))
                    .symbol(.circle).foregroundStyle(WakeInk.teal)
            }.frame(height: 155)
                .chartXAxis { AxisMarks(values: station.log.map(\.day)) { AxisValueLabel() } }
                .accessibilityLabel(meter.rawValue + " by watch")
        }
    }

    private func journalTotals() -> some View {
        Section("Passage totals") {
            PlantReading("Distance from first engineering watch", value: PlantFormat.volume(station.fuel.totalMiles, "nm"))
            PlantReading("Fuel consumed", value: PlantFormat.volume(station.log.reduce(0) { $0 + $1.burnt }, "L"))
            PlantReading("Engineering quotes", value: PlantFormat.cash(station.log.reduce(0) { $0 + $1.cost }))
            PlantReading("Watches recorded", value: "\(station.log.count) of \(voyage.days - station.enteredDay + 1)")
        }
    }
}

private struct PlantJournalSlip: View {
    let entry: PlantWatchRecord
    var body: some View {
        List {
            Section("End of watch") {
                PlantReading("Engineering quote", value: PlantFormat.cash(entry.cost))
                PlantReading("Quoted mood effect", value: entry.mood.formatted(.number.sign(strategy: .always())))
                PlantReading("Passage / fuel burn", value: "\(entry.miles) nm / \(PlantFormat.volume(entry.burnt, "L"))")
                PlantReading("Electrical service", value: "\(entry.servedPercent)%")
                PlantReading("Cabin temperature", value: PlantFormat.decimal(Double(entry.cabinTenths) / 10, "°C"))
                PlantReading("Workshop time", value: PlantFormat.volume(entry.workshopHours, "h"))
            }
            Section("Closing stores") {
                PlantReading("Fuel", value: PlantFormat.volume(entry.fuel, "L"))
                PlantReading("Freshwater", value: PlantFormat.volume(entry.fresh, "m³"))
                PlantReading("Battery", value: PlantFormat.volume(entry.battery, "kWh"))
                PlantReading("Contained effluent", value: PlantFormat.volume(entry.contained, "m³"))
            }
        }.plantDeskStyle("Engineering · Day \(entry.day)")
    }
}
