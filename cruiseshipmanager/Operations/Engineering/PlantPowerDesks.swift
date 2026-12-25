import SwiftUI

struct PlantPowerDesk: View {
    @Binding var station: PlantStation
    let voyage: WakeVoyage

    var body: some View {
        let balance = station.evaluate(voyage)
        List {
            Section("Supply routing") {
                Picker("Load priority", selection: $station.grid.priority) {
                    ForEach(PlantPriority.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Use shore power in port", isOn: $station.grid.shoreEnabled)
                PlantReading("Shore draw", value: PlantFormat.volume(balance.grid.shoreKW, "kW"))
                PlantReading("Set and shore headroom before fuel limits", value: PlantFormat.volume(balance.grid.spareKW, "kW"))
                Button("Dispatch sets for this watch") { station.alignGeneration(voyage) }.accessibilityIdentifier("plant.balance")
            }
            Section("Generator settings") {
                ForEach(PlantGrid.sets) { unit in unitControl(unit, report: balance) }
            }
            Section {
                NavigationLink { PlantResilienceDesk(station: $station, voyage: voyage) } label: {
                    Label("Run generator reserve trials", systemImage: "waveform.path.ecg")
                }
            }
            battery(balance)
            Section {
                ForEach(station.grid.priority.order) { circuit in circuitRow(circuit, balance.grid) }
            } header: { Text("Delivery order") } footer: {
                Text("Higher circuits receive power first. Generator output is limited by condition, workshop downtime and available fuel.")
            }
        }.plantDeskStyle("Switchboard")
    }

    private func unitControl(_ unit: PlantMachine, report: PlantDayBalance) -> some View {
        let mode = Binding<PlantDispatch>(get: { station.grid.modes[unit] ?? .idle }, set: { station.grid.modes[unit] = $0 })
        return VStack(alignment: .leading, spacing: 5) {
            Picker(unit.rawValue, selection: mode) { ForEach(PlantDispatch.allCases) { Text($0.rawValue).tag($0) } }
            Text("\(report.grid.units[unit] ?? 0) kW delivered · \(report.grid.loadingPercent(unit))% rated load · \(station.workshop.condition(unit))% condition")
                .font(.footnote).foregroundStyle(WakeInk.muted)
            if report.shift.offline.contains(unit) {
                Label("Offline for this shift", systemImage: "wrench").font(.footnote)
            } else {
                Button("Plan with this set held in reserve") { station.alignGeneration(voyage, reserveUnit: unit) }
                    .font(.footnote).buttonStyle(.borderless).frame(minHeight: 44)
            }
        }
    }

    private func battery(_ report: PlantDayBalance) -> some View {
        Section("Buffer battery") {
            Picker("Bank mode", selection: $station.grid.batteryMode) {
                ForEach(PlantBatteryMode.allCases) { Text($0.rawValue).tag($0) }
            }
            Stepper("Protected charge · \(station.grid.bankReserve)%", value: $station.grid.bankReserve, in: 0...80, step: 5)
            PlantReading("Opening → closing", value: "\(station.grid.batteryKWh) → \(report.grid.batteryEnd) kWh")
            PlantReading("Discharge / stored", value: "\(report.grid.batteryKW) kW / \(report.grid.storedKWh) kWh")
            Text("A scheduled recharge uses available surplus. Each conversion retains 90% of the energy.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func circuitRow(_ circuit: PlantCircuit, _ report: PlantGridReport) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            PlantReading(circuit.rawValue, value: "\(report.served[circuit] ?? 0) / \(report.demand[circuit] ?? 0) kW")
            if report.shortfall(circuit) > 0 {
                Label("Short by \(report.shortfall(circuit)) kW", systemImage: "bolt.slash").font(.footnote).foregroundStyle(WakeInk.orange)
            }
        }
    }
}

struct PlantFuelDesk: View {
    @Binding var station: PlantStation
    let voyage: WakeVoyage

    var body: some View {
        let b = station.evaluate(voyage)
        List {
            passageOrders(b)
            Section("Bunker plan") {
                Stepper("Port lift · " + PlantFormat.volume(station.fuel.bunkerOrder, "L"), value: $station.fuel.bunkerOrder, in: 0...24_000, step: 2_000)
                Stepper("Protected bunker · \(station.fuel.reservePercent)%", value: $station.fuel.reservePercent, in: 0...30, step: 5)
                Button("Estimate bunker order") { station.planBunker(voyage) }
                    .disabled(!b.context.alongside && PlantConditions.nextPier(after: voyage.day, voyage: voyage) == nil)
                PlantReading("Delivery this watch", value: PlantFormat.volume(b.fuel.loaded, "L"))
                let next = PlantConditions.nextPier(after: voyage.day, voyage: voyage)
                Text(next.map { "Next scheduled berth: day \($0). A lift is received once at the next available berth." }
                     ?? "No later pier call under the current berth plan.")
                    .font(.footnote).foregroundStyle(WakeInk.muted)
            }
            fuelLedger(b)
            Section("Hull service") {
                Toggle("Clean at next berth", isOn: $station.fuel.cleanAtPort)
                PlantReading("Hull drag index", value: "\(station.fuel.fouling) / 40")
                Text("A booked cleaning reduces accumulated drag by up to 16 points before the port watch.")
                    .font(.footnote).foregroundStyle(WakeInk.muted)
            }
        }.plantDeskStyle("Fuel & passage")
    }

    private func passageOrders(_ b: PlantDayBalance) -> some View {
        Section("Underway plan") {
            Stepper("Ordered speed · \(station.fuel.speed) kn", value: $station.fuel.speed, in: 10...22)
            Button("Match itinerary speed") { station.fuel.speed = station.fuel.scheduleSpeed(b.context) }
            Picker("Scarce fuel priority", selection: $station.fuel.priority) {
                ForEach(PlantFuelPriority.allCases) { Text($0.rawValue).tag($0) }
            }
            PlantReading("Estimated passage", value: "\(b.fuel.miles) / \(b.context.miles) nm")
            PlantReading("Underway window", value: "\(b.context.underwayHours) hours")
        }
    }

    private func fuelLedger(_ b: PlantDayBalance) -> some View {
        Section("Fuel balance") {
            PlantReading("Opening bunker", value: PlantFormat.volume(station.fuel.litres, "L"))
            PlantReading("Generators", value: "\(PlantFormat.volume(b.fuel.generatorUse, "L")) · \(b.fuel.generatorShare())% of burn")
            PlantReading("Propulsion", value: PlantFormat.volume(b.fuel.propulsionUse, "L"))
            PlantReading("Closing bunker", value: PlantFormat.volume(b.fuel.closingFuel, "L"))
            PlantReading("Propulsion-only range", value: PlantFormat.volume(b.fuel.remainingRange(), "nm"))
            Text("Range uses today's modeled burn per mile above the protected reserve. It excludes future hotel loads.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }
}

private struct PlantResilienceDesk: View {
    @Binding var station: PlantStation
    let voyage: WakeVoyage
    @State private var staged: PlantMachine?

    var body: some View {
        let trials = PlantReserveSurvey.run(station, voyage: voyage)
        List {
            Section("Single-set outage") {
                Text(PlantReserveSurvey.redundancyVerdict(trials)).font(.headline)
                Text("Each case removes one set for this watch. Recovery dispatches the remaining sets, enables the buffer and gives core and galley loads first call.")
                    .font(.footnote).foregroundStyle(WakeInk.muted)
            }
            ForEach(trials) { trial in caseSheet(trial) }
            if let staged { Text("Draft holds the " + staged.rawValue.lowercased() + " in reserve.").foregroundStyle(WakeInk.teal) }
        }.plantDeskStyle("Reserve trials")
    }

    private func caseSheet(_ trial: PlantSetTrial) -> some View {
        Section(trial.unit.rawValue + " off") {
            PlantReading("Service before / during / recovery", value: "\(trial.baseline.gridUtilisation()) / \(trial.outage.gridUtilisation()) / \(trial.replacement.gridUtilisation())%")
            PlantReading("Lost / recovered power", value: "\(trial.lostPower()) / \(trial.recoveredPower()) kW")
            PlantReading("Core and meal service", value: trial.coreServiceHolds() ? "Covered after dispatch" : "Limited after dispatch")
            PlantReading("Fuel after recovery", value: PlantFormat.volume(trial.replacement.fuel.closingFuel, "L"))
            Button("Stage this standby plan") { stage(trial.unit) }
        }
    }

    private func stage(_ unit: PlantMachine) {
        station = PlantReserveSurvey.replacementOrders(for: unit, from: station, voyage: voyage)
        staged = unit
    }
}
