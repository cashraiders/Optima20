import SwiftUI

struct GalleySeatingDesk: View {
    @Binding var station: GalleyStation
    let voyage: WakeVoyage
    @State private var meal: GalleyMeal = .lunch

    var body: some View {
        let covers = GalleyManifest.turnout(for: meal, voyage: voyage, appetite: .expected)
        let staff = station.cooking.roomStaff(from: voyage.allocation(for: .dining).crew)
        let waves = station.hall.schedule(covers: covers, meal: meal, roomCrew: staff)
        GalleySheet(title: "Dining room") {
            Section { GalleyMealSelector(meal: $meal) }
            roomSettings()
            arrivalSchedule(waves, covers: covers, staff: staff)
            capacityAdvice(covers: covers, staff: staff)
        }
    }

    private func roomSettings() -> some View {
        Section("Room plan · all meals") {
            Picker("Layout", selection: $station.hall.layout) {
                ForEach(GalleyRoomLayout.allCases) { Text($0.rawValue).tag($0) }
            }
            Stepper("Dining tables · \(station.hall.tables)", value: $station.hall.tables, in: 6...18)
            Stepper("Arrival waves · \(station.hall.sittings)", value: $station.hall.sittings, in: 1...3)
            Stepper("Wave interval · \(station.hall.interval) min", value: $station.hall.interval, in: 15...45, step: 5)
            Picker("Arrival pattern", selection: $station.hall.arrivals) {
                ForEach(GalleyArrivals.allCases) { Text($0.rawValue).tag($0) }
            }
        }
    }

    private func arrivalSchedule(_ waves: [GalleyWave], covers: Int, staff: Int) -> some View {
        Section("Table turns") {
            LabeledContent("Seats per turn", value: String(station.hall.seatsPerWave()))
            LabeledContent("Turn and reset", value: "\(station.hall.serviceCycle(roomCrew: staff)) min")
            ForEach(waves) { wave in
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(GalleyClock.time(wave.arrival)) · \(wave.served)/\(wave.arrivals) seated").font(.headline)
                    Text("Mean wait \(wave.meanWait) min · longest \(wave.longest) min").font(.footnote).foregroundStyle(WakeInk.muted)
                }
            }
            LabeledContent("Mean wait", value: "\(station.hall.weightedWait(in: waves)) min")
        }
    }

    private func capacityAdvice(covers: Int, staff: Int) -> some View {
        let count = station.hall.recommendTables(covers: covers, meal: meal, roomCrew: staff)
        return Section {
            Button("Set \(count) tables for \(meal.rawValue.lowercased()) demand") { station.hall.tables = count }
                .disabled(count == station.hall.tables)
        } footer: { Text("Uses the smallest room plan that seats all expected guests at a mean wait of eight minutes or less, up to 18 tables.") }
    }
}

struct GalleyCookDesk: View {
    @Binding var station: GalleyStation
    let voyage: WakeVoyage
    @State private var meal: GalleyMeal = .lunch
    var body: some View {
        let run = station.preview(voyage)
        let ticket = run.tickets.first { $0.meal == meal }
        GalleySheet(title: "Production line") {
            Section { GalleyMealSelector(meal: $meal) }
            shiftControls()
            if let ticket { batchDocket(ticket); rigLoad(ticket) }
            teamTrials()
        }
    }

    private func shiftControls() -> some View {
        Section("Kitchen shift") {
            Stepper("Lead time · \(station.cooking.lead) min", value: $station.cooking.lead, in: 30...90, step: 5)
            LabeledContent("Start prep", value: GalleyClock.time(station.cooking.startup(at: meal)))
            Picker("Batch sequence", selection: $station.cooking.priority) {
                ForEach(GalleySequence.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Extra line", selection: $station.cooking.extraLine) {
                Text("None").tag(Optional<GalleyRig>.none)
                ForEach(GalleyRig.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }
            LabeledContent("Shift charge", value: "$\(station.cooking.equipmentCharge())")
        }
    }

    private func batchDocket(_ ticket: GalleyMealTicket) -> some View {
        Section("Batch docket") {
            ForEach(ticket.kitchen.runs) { run in
                VStack(alignment: .leading, spacing: 4) {
                    Text(run.dish.rawValue).font(.headline)
                    Text("\(run.prepared)/\(run.requested) pans · \(run.activeMinutes) staff-min · \(run.bottleneck())").font(.subheadline)
                    if run.equipmentShort + run.laborShort > 0 {
                        Text("Equipment gap \(run.equipmentShort) pans · labor gap \(run.laborShort) pans").font(.caption).foregroundStyle(WakeInk.orange)
                    }
                }
            }
            LabeledContent("Staff-minutes left", value: String(ticket.kitchen.hands))
        }
    }

    private func rigLoad(_ ticket: GalleyMealTicket) -> some View {
        let demand = station.allocateRange(for: meal, voyage: voyage)
        let advised = station.recommendedExtraLine(voyage: voyage)
        return Section("Equipment load") {
            ForEach(GalleyRig.allCases) { rig in
                LabeledContent(rig.rawValue, value: "\(demand[rig, default: 0]) / \(station.cooking.machineMinutes(at: rig)) min")
            }
            if let rig = ticket.kitchen.busiestRig() { LabeledContent("Highest utilization", value: rig.rawValue) }
            Button(advised.map { "Assign spare line to " + $0.rawValue.lowercased() } ?? "Release spare line") {
                station.cooking.extraLine = advised
            }.disabled(advised == station.cooking.extraLine)
        }
    }

    private func teamTrials() -> some View {
        Section {
            ForEach(station.crewTrials(voyage: voyage), id: \.hands) { trial in
                Button {
                    station.cooking.roomHands = trial.hands
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("\(trial.hands) on tables").foregroundStyle(WakeInk.navy)
                            Text("\(trial.served) daily covers · \(trial.wait) min mean wait").font(.footnote).foregroundStyle(WakeInk.muted)
                        }
                        Spacer()
                        if station.cooking.roomHands == trial.hands { Image(systemName: "checkmark") }
                    }
                }
            }
        } header: { Text("Crew split trials") }
        footer: { Text("Remaining dining crew cook the meal. With no room hosts, half the tables open for self-seating. Select a row to adopt that split across the day.") }
    }
}
