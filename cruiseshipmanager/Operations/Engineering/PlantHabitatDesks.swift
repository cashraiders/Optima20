import SwiftUI

struct PlantWaterDesk: View {
    @Binding var station: PlantStation
    let voyage: WakeVoyage

    var body: some View {
        let b = station.evaluate(voyage)
        List {
            production(b)
            Section("Supply policy") {
                Picker("Service level", selection: $station.water.policy) { ForEach(PlantWaterPolicy.allCases) { Text($0.rawValue).tag($0) } }
                Toggle("Use recovered water for laundry", isOn: $station.water.reuseLaundry)
                Stepper("Port landing · \(station.water.landingOrder) m³", value: $station.water.landingOrder, in: 0...160, step: 20)
                Stepper("Tank reserve · \(station.water.targetReserve)%", value: $station.water.targetReserve, in: 10...60, step: 5)
                Button("Match production to reserve") { station.planFreshWater(voyage) }
            }
            demandLedger(b)
            tankBalance(b)
        }.plantDeskStyle("Water works")
    }

    private func production(_ b: PlantDayBalance) -> some View {
        Section("Water maker") {
            Stepper("Daily setpoint · \(station.water.production) m³", value: $station.water.production, in: 0...240, step: 20)
            PlantReading("Projected yield", value: PlantFormat.volume(b.water.made, "m³"))
            PlantReading("Power delivered", value: "\(b.grid.served[.water] ?? 0) / \(b.grid.demand[.water] ?? 0) kW")
            PlantReading("Membrane scale", value: "\(station.water.membraneScale) / 65")
            Toggle("Flush membrane this watch", isOn: $station.water.flush)
            Text("A flush pauses production, uses 10 m³ and removes up to 25 scale points.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func demandLedger(_ b: PlantDayBalance) -> some View {
        Section("Consumer demand") {
            PlantReading("Guest services", value: "\(station.water.guestDemand(b.context)) m³ · \(b.water.unmetGuest) short")
            PlantReading("Laundry", value: "\(station.water.laundryDemand(b.context)) m³ · \(b.water.recycled) recovered")
            PlantReading("Wet amenities", value: "\(station.water.amenityDemand(b.context)) m³ · \(b.water.unmetAmenities) short")
        }
    }

    private func tankBalance(_ b: PlantDayBalance) -> some View {
        Section("Tank balance") {
            PlantReading("Freshwater opening → closing", value: "\(station.water.fresh) → \(b.water.closingFresh) m³")
            PlantReading("Port landing / fresh draw", value: "\(b.water.landed) / \(b.water.consumed) m³")
            PlantReading("Recovered closing tank", value: PlantFormat.volume(b.water.closingRecovered, "m³"))
            PlantReading("Surplus over tank capacity", value: PlantFormat.volume(b.water.discarded, "m³"))
            let demand = station.water.guestDemand(b.context) + station.water.laundryDemand(b.context) + station.water.amenityDemand(b.context)
            PlantReading("Fresh tank at today's demand", value: PlantFormat.decimal(b.water.autonomy(nextDemand: demand), "days"))
        }
    }
}

struct PlantClimateDesk: View {
    @Binding var station: PlantStation
    let voyage: WakeVoyage

    var body: some View {
        let b = station.evaluate(voyage)
        List {
            Section("Climate orders") {
                Picker("First served", selection: $station.climate.priority) { ForEach(PlantZone.allCases) { Text($0.rawValue).tag($0) } }
                Picker("Circulation", selection: $station.climate.ventilation) { ForEach(PlantVentilation.allCases) { Text($0.rawValue).tag($0) } }
                Toggle("Recover heat in cool weather", isOn: $station.climate.recoverHeat)
                Button("Apply weather setback") { station.climate.thermalSetback(b.context) }
                Button("Set all zones to 22 °C") { station.climate.setAll(22) }
            }
            Section("Zone setpoints") { ForEach(PlantZone.allCases) { zoneRow($0, b) } }
            thermalBalance(b)
        }.plantDeskStyle("Climate control")
    }

    private func zoneRow(_ zone: PlantZone, _ b: PlantDayBalance) -> some View {
        let setting = Binding<Int>(get: { station.climate.setpoints[zone] ?? 22 }, set: { station.climate.setpoints[zone] = $0 })
        return VStack(alignment: .leading, spacing: 5) {
            Stepper("\(zone.rawValue) · \(setting.wrappedValue) °C", value: setting, in: 18...26)
            Text("Projected \(PlantFormat.decimal(b.comfort.degrees(zone), "°C")) · \(b.comfort.served[zone] ?? 0) of \(b.comfort.demand[zone] ?? 0) kW delivered")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func thermalBalance(_ b: PlantDayBalance) -> some View {
        Section("Heat balance") {
            PlantReading("Outside air / sea", value: "\(PlantFormat.decimal(b.context.air, "°C")) / \(PlantFormat.decimal(b.context.sea, "°C"))")
            PlantReading("Climate load served", value: "\(b.comfort.ventilationServed())%")
            ForEach(b.comfort.rankedZones()) { zone in
                let deviation = b.comfort.excess(zone)
                PlantReading(zone.rawValue, value: deviation > 0 ? PlantFormat.decimal(deviation, "°C outside band") : "Within comfort band")
            }
            Text("Comfort band: 19.5–25.5 °C. Each zone carries its closing temperature into the next watch.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }
}

struct PlantWasteDesk: View {
    @Binding var station: PlantStation
    let voyage: WakeVoyage

    var body: some View {
        let b = station.evaluate(voyage)
        List {
            Section("Handling plan") {
                Picker("Treatment shift", selection: $station.environment.mode) {
                    ForEach(PlantWasteMode.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Book port reception", isOn: $station.environment.bookReception)
                Stepper("Sorting crew · \(station.environment.sortingCrew)", value: $station.environment.sortingCrew, in: 0...3)
                Text("Recovered materials stay in stores until a booked pier call. Treatment capacity shares power with amenities.")
                    .font(.footnote).foregroundStyle(WakeInk.muted)
            }
            treatment(b)
            portOutlook(b)
        }.plantDeskStyle("Environmental desk")
    }

    private func treatment(_ b: PlantDayBalance) -> some View {
        Section("Contained water") {
            PlantReading("Incoming / processed", value: "\(b.environment.incoming) / \(b.environment.processed) m³")
            PlantReading("Landed ashore", value: PlantFormat.volume(b.environment.offloaded, "m³"))
            PlantReading("Closing holding tank", value: "\(b.environment.closing) of 460 m³")
            PlantReading("Contingency holding", value: PlantFormat.volume(b.environment.overflow, "m³"))
            PlantReading("Recovered crates / landed", value: "\(b.environment.crates) / \(b.environment.sentCrates)")
            PlantReading("Sorting team / mixed crates", value: "\(b.environment.sortCrew) crew / \(b.environment.unsorted) crates")
            PlantReading("Handling charge", value: PlantFormat.cash(b.environment.handlingCharge()))
        }
    }

    private func portOutlook(_ b: PlantDayBalance) -> some View {
        let next = PlantConditions.nextPier(after: voyage.day, voyage: voyage)
        let horizon = (next ?? voyage.days) - voyage.day
        return Section("Reception outlook") {
            Text(b.environment.disposition()).font(.headline)
            PlantReading("Next pier", value: next.map { "Day " + String($0) } ?? "None under current plan")
            let holding = station.environment.forecastHolding(horizon, inflow: b.environment.incoming)
            PlantReading("Tank at horizon", value: PlantFormat.volume(holding, "m³"))
            Text("This estimate holds today's inflow constant and assumes full treatment power until the next pier or the end of the voyage.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }
}
