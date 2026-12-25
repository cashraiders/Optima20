import SwiftUI

enum PierTime {
    static func label(_ minutes: Int) -> String {
        let clock = String(format: "%02d:%02d", minutes / 60 % 24, minutes % 60)
        return minutes >= 1_440 ? "\(clock) +1" : clock
    }

    static func range(_ plan: PortApproach, call: PortAlmanac) -> String {
        let first = call.openTime(plan), last = call.lastBoarding(plan)
        return first >= last ? "Window closed" : label(first) + " – " + label(last)
    }
}

struct ShoreConsole: View {
    @Binding var station: ShoreStation
    let voyage: WakeVoyage

    var body: some View {
        let landing = voyage.nextLanding()
        ShoreCallPlanner(station: $station, voyage: landing, atSea: landing.day != voyage.day)
    }
}

private struct ShoreCallPlanner: View {
    @Binding var station: ShoreStation
    let voyage: WakeVoyage
    let atSea: Bool

    var body: some View {
        let run = station.simulate(voyage)
        List {
            Section {
                scoreboard(run)
                NavigationLink { HarborClock(run: run) } label: {
                    Label("Passenger movements", systemImage: "clock.arrow.2.circlepath")
                }.accessibilityIdentifier("shore.movements")
            }
            Section("Passage") {
                NavigationLink { ApproachDesk(station: $station, voyage: voyage) } label: {
                    choice("Arrival & berth", icon: "sailboat", note: run.plan.pace.rawValue + " · " + run.plan.berth.rawValue)
                }.accessibilityIdentifier("shore.approach")
                NavigationLink { BerthContest(station: $station, voyage: voyage) } label: {
                    choice("Compare approaches", icon: "point.topleft.down.to.point.bottomright.curvepath", note: "Nine timing and cost options")
                }.accessibilityIdentifier("shore.compare")
                NavigationLink { ShoreItinerary(station: station, voyage: voyage) } label: {
                    choice("Port calendar", icon: "calendar", note: "Past calls and projected delays")
                }
            }
            Section("Excursions") {
                NavigationLink { TourBoard(station: $station, voyage: voyage) } label: {
                    choice("Bookings & gate order", icon: "ticket", note: "\(run.record.served) ashore · \(run.record.booked - run.record.served) unserved")
                }.accessibilityIdentifier("shore.tours")
                ForEach(run.manifest.orders) { request in
                    NavigationLink {
                        TourEditor(station: $station, voyage: voyage, tour: request.tour)
                    } label: {
                        LabeledContent(request.tour.rawValue, value: "\(run.boarded(request.tour))/\(request.tour.expectedGuests(run.call))")
                    }
                }
            }
        }
        .scrollContentBackground(.hidden).background(WakeInk.paper)
    }

    private func scoreboard(_ run: ShoreRun) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if atSea { Text("At sea today. Plan the next call without a charge this watch.").font(.footnote).foregroundStyle(WakeInk.teal) }
            WakeFolioMark(title: "Simulated port call  /  Day \(voyage.day)")
            Text(run.record.port).font(WakeInk.deckTitle)
            Text(PierTime.range(run.plan, call: run.call)).font(.title3.monospacedDigit())
            HStack {
                Label(run.call.weather.outlook(), systemImage: "wind")
                Spacer()
                Text("\(run.call.weather.warmth)°C")
            }.font(.subheadline).foregroundStyle(WakeInk.muted)
            AccessTrace(run: run)
            Text(run.call.advice(for: run.plan)).font(.footnote)
            LabeledContent("Tour rating", value: "\(run.record.rating)/100")
            LabeledContent("Next delay", value: "\(run.spillover()) min")
        }.padding(.vertical, 6)
    }

    private func choice(_ name: String, icon: String, note: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.headline)
                Text(note).font(.caption).foregroundStyle(WakeInk.muted)
            }
        } icon: { Image(systemName: icon).foregroundStyle(WakeInk.teal) }
    }
}

private struct AccessTrace: View {
    let run: ShoreRun
    var body: some View {
        VStack(spacing: 4) {
            Canvas { ctx, size in
                let field = CGRect(origin: .zero, size: size)
                let left = position(run.call.openTime(run.plan), width: field.width)
                let right = position(run.call.lastBoarding(run.plan), width: field.width)
                let span = CGRect(x: left, y: 0, width: max(0, right - left), height: size.height)
                ctx.fill(Path(span), with: .color(WakeInk.teal.opacity(0.13)))
                ctx.stroke(curve(in: field), with: .color(WakeInk.teal), lineWidth: 2)
                for party in run.groups {
                    let x = position(party.outbound, width: size.width)
                    ctx.fill(Path(CGRect(x: x, y: size.height - 11, width: 2, height: 11)), with: .color(WakeInk.orange))
                }
            }.frame(height: 76)
            HStack { Text("06:00"); Spacer(); Text("Tide · Gate releases"); Spacer(); Text("20:00") }
                .font(.caption.monospacedDigit()).foregroundStyle(WakeInk.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tide peak \(PierTime.label(run.call.weather.tidePeak)), \(run.groups.count) gate releases")
    }

    private func curve(in field: CGRect) -> Path {
        var path = Path()
        for minute in stride(from: 360, through: 1200, by: 10) {
            let level = CGFloat(run.call.weather.tideLevel(at: minute)) / 260
            let point = CGPoint(x: position(minute, width: field.width), y: (field.height - 12) * (1 - level))
            if minute == 360 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    private func position(_ minute: Int, width: CGFloat) -> CGFloat {
        min(width, max(0, CGFloat(minute - 360) / 840 * width))
    }
}

private struct ApproachDesk: View {
    @Binding var station: ShoreStation
    let voyage: WakeVoyage

    var body: some View {
        let run = station.simulate(voyage)
        Form {
            Section("Port window · " + PierTime.range(run.plan, call: run.call)) {
                AccessTrace(run: run)
                Text(run.call.advice(for: run.plan)).font(.callout)
            }
            passage(run.call)
            landing(run)
            conditions(run.call)
        }.navigationTitle("Arrival & berth")
    }

    private func passage(_ call: PortAlmanac) -> some View {
        Section("Passage · \(call.lane) nautical miles") {
            Picker("Pace", selection: $station.approach.pace) {
                ForEach(SeaPace.allCases, id: \.self) { Text("\($0.rawValue) · \($0.knots) kn").tag($0) }
            }
            LabeledContent("Delay carried in", value: "\(call.recovery) min")
            LabeledContent("Pilot aboard", value: PierTime.label(call.pilotArrival(station.approach.pace)))
            Picker("Mooring", selection: $station.approach.berth) {
                ForEach(DockChoice.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if station.approach.berth == .launch {
                Stepper("Tenders · \(station.approach.boats)", value: $station.approach.boats, in: 1...3)
            }
        }
    }

    private func landing(_ run: ShoreRun) -> some View {
        Section("Gangway") {
            Stepper("Gate teams · \(run.plan.gateTeams)", value: $station.approach.gateTeams, in: 1...4)
            Stepper("Return buffer · \(run.plan.returnBuffer) min", value: $station.approach.returnBuffer, in: 15...105, step: 15)
            Stepper("Extend stay · \(run.plan.extend) min", value: $station.approach.extend, in: 0...60, step: 15)
            LabeledContent("Release rate", value: "\(run.call.openingSeats(run.plan)) every \(run.call.gateInterval(run.plan)) min")
            LabeledContent("Contract", value: WakeWorkingFormat.dollars(run.call.contractCost(run.plan)))
            LabeledContent("Including tours", value: WakeWorkingFormat.dollars(run.record.bill))
        }
    }

    private func conditions(_ call: PortAlmanac) -> some View {
        Section("Simulated conditions") {
            LabeledContent("Wind", value: "\(call.weather.wind) kn")
            LabeledContent("Swell", value: "\(call.weather.swell * 10) cm")
            LabeledContent("Visibility", value: "\(call.weather.visibility) km")
            LabeledContent("Tide peak", value: PierTime.label(call.weather.tidePeak))
            Text("Tenders pause at 200 cm. Pier entry waits for 114 cm of tide, or 78 cm with a priority booking. These fictional values apply only to this exercise.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }
}

private struct BerthContest: View {
    @Binding var station: ShoreStation
    let voyage: WakeVoyage
    @State private var priority = HarborAim.guests
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                Picker("Rank by", selection: $priority) {
                    ForEach(HarborAim.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Text("Choose an approach to try in your draft. Tour reservations stay fixed.").font(.footnote)
            }
            ForEach(station.comparisons(voyage, orderedBy: priority)) { item in
                Button { choose(item) } label: { option(item) }
                    .buttonStyle(.plain)
            }
        }.navigationTitle("Compare approaches")
    }

    private func choose(_ item: ApproachComparison) {
        station.approach = item.option
        dismiss()
    }

    private func option(_ item: ApproachComparison) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(item.option.pace.rawValue + " · " + item.option.berth.rawValue).font(.headline)
                if item.option == station.approach { Image(systemName: "checkmark").foregroundStyle(WakeInk.teal) }
            }
            Text("$\(item.score.bill) · \(item.score.rating)/100 · \(item.score.served) guests")
            Text("Next delay \(item.minutes) min · \(item.score.late) late").foregroundStyle(WakeInk.muted)
        }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}

private struct TourBoard: View {
    @Binding var station: ShoreStation
    let voyage: WakeVoyage
    @State private var receipt: String?

    var body: some View {
        let run = station.simulate(voyage)
        List {
            Section {
                Text("\(run.record.served) of \(run.record.booked) requests fit · \(run.record.rating)/100").font(.headline)
                Menu("Rebuild bookings") {
                    ForEach(ExcursionPolicy.allCases, id: \.self) { goal in
                        Button(goal.rawValue) { arrange(goal, run: run) }
                    }
                }
                Button("Space out departures") { stagger(run) }
                Button("Find best gate order") { optimize(run) }.accessibilityIdentifier("shore.optimize")
                if let receipt { Text(receipt).font(.footnote).foregroundStyle(WakeInk.teal) }
            }
            Section("Gate order") {
                ForEach(run.manifest.orders) { item in
                    NavigationLink { TourEditor(station: $station, voyage: voyage, tour: item.tour) } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.tour.rawValue).font(.headline)
                                Text(run.feasibility(item.tour)).font(.footnote).foregroundStyle(WakeInk.muted)
                            }
                        } icon: { Image(systemName: item.tour.symbol) }
                    }
                }.onMove { from, to in station.manifest.orders.move(fromOffsets: from, toOffset: to); receipt = nil }
            }
        }
        .navigationTitle("Bookings")
        .toolbar { EditButton() }
    }

    private func arrange(_ policy: ExcursionPolicy, run: ShoreRun) {
        station.manifest.arrange(policy, call: run.call, plan: run.plan)
        receipt = "Rebuilt using \(policy.rawValue.lowercased()). Review each tour before posting."
    }

    private func stagger(_ run: ShoreRun) {
        station.manifest.stagger(run.call, plan: run.plan)
        let updated = station.simulate(voyage)
        receipt = "Total wait changed from \(run.record.guestMinutes) to \(updated.record.guestMinutes) passenger minutes."
    }

    private func optimize(_ run: ShoreRun) {
        station.optimizeQueue(voyage)
        let final = station.simulate(voyage)
        receipt = "Compared 24 gate orders. Rating \(run.record.rating) → \(final.record.rating). \(final.record.served) guests served."
    }
}

private struct TourEditor: View {
    @Binding var station: ShoreStation
    let voyage: WakeVoyage
    let tour: LandingTour

    var body: some View {
        let run = station.simulate(voyage)
        Form {
            if let index = station.manifest.orders.firstIndex(where: { $0.tour == tour }) {
                let item = station.manifest.orders[index]
                Section {
                    Text(run.feasibility(tour)).font(.headline)
                    LabeledContent("Expected requests", value: "\(tour.expectedGuests(run.call))")
                    LabeledContent("Boarded", value: "\(run.boarded(tour))")
                    LabeledContent("Time ashore", value: "\(tour.timeAshore(run.call, privateGuide: item.guide)) min")
                    LabeledContent("Appeal", value: "\(tour.appeal(run.call))/100")
                }
                Section("Reservations") {
                    Stepper("Place limit · \(item.seats)", value: $station.manifest.orders[index].seats, in: 0...TourReservation.seatLimit)
                    Button("Match requests") {
                        station.manifest.orders[index].seats = min(TourReservation.seatLimit, tour.expectedGuests(run.call))
                    }
                    Stepper("Delay · \(item.offset) min", value: $station.manifest.orders[index].offset, in: 0...180, step: 15)
                    Toggle("Private guide", isOn: $station.manifest.orders[index].guide)
                    Button("Release first") { station.manifest.promote(tour) }.disabled(index == 0)
                    Text("Each guide reduces time ashore by 15 minutes and helps avoid delays. A group can hold up to \(tour.groupLimit) guests.")
                        .font(.footnote)
                }
                Section("Outbound → aboard") {
                    let groups = run.groups.filter { $0.tour == tour }
                    if groups.isEmpty { Text("No groups depart under this plan.") }
                    ForEach(groups) { party in
                        LabeledContent("\(party.size) guests", value: PierTime.label(party.outbound) + " → " + PierTime.label(party.inbound))
                    }
                }
            }
        }.navigationTitle(tour.rawValue)
    }
}

private struct HarborClock: View {
    let run: ShoreRun
    @State private var progress = 0.5
    @State private var returning = false

    var body: some View {
        let dispatch = PierDispatch(call: run.call, plan: run.plan)
        let start = run.call.openTime(run.plan)
        let end = max(start + 1, run.lastReturn()?.inbound ?? run.call.lastBoarding(run.plan))
        let minute = start + Int(Double(end - start) * progress)
        let account = dispatch.account(at: minute, parties: run.groups)
        let peak = dispatch.peakAshore(run.groups)
        List {
            Section("Rehearse the port call") {
                Text(PierTime.label(minute)).font(WakeInk.deckTitle).monospacedDigit()
                Slider(value: $progress).accessibilityLabel("Time within port call")
                LabeledContent("Waiting", value: "\(account.waiting)")
                LabeledContent("Off ship", value: "\(account.away)")
                LabeledContent("Back on board", value: "\(account.returned)")
                if let longest = run.longestQueue() {
                    Button("Inspect peak · \(peak.guests) off ship") { progress = Double(peak.minute - start) / Double(end - start) }
                    Text("Longest queue · \(longest.tour.rawValue), \(longest.wait) min").font(.footnote)
                }
            }
            Section {
                Picker("Order", selection: $returning) { Text("Outbound").tag(false); Text("Returning").tag(true) }.pickerStyle(.segmented)
                if run.groups.isEmpty { Text("No confirmed groups. Review the berth and bookings.") }
                ForEach(returning ? run.groups.sorted { $0.inbound < $1.inbound } : run.groups) { group in
                    movement(group, minute: minute)
                }
            }
        }.navigationTitle("Passenger movements")
    }

    private func movement(_ party: LandingParty, minute: Int) -> some View {
        let status = minute < party.outbound ? "Waiting" : (minute < party.inbound ? "Off ship" : "Back")
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(party.tour.rawValue) · \(party.size) guests").font(.headline)
            Text("\(PierTime.label(party.outbound)) → \(PierTime.label(party.inbound)) · \(status)").font(.subheadline)
            let delay = party.delay(after: run.call.lastBoarding(run.plan))
            if delay > 0 { Text("Hold departure \(delay) min").foregroundStyle(WakeInk.orange) }
        }
    }
}

private struct ShoreItinerary: View {
    let station: ShoreStation
    let voyage: WakeVoyage

    var body: some View {
        List {
            if !station.calls.isEmpty {
                Section("Recorded calls") { ForEach(station.calls) { callRow($0) } }
            }
            Section {
                ForEach(station.itinerary(voyage)) { callRow($0) }
            } header: { Text("Planned calls") } footer: {
                Text("Keeps today’s bookings, staffing and passenger mood. Each delay carries into the next simulated approach.")
            }
        }.navigationTitle("Port calendar")
    }

    private func callRow(_ record: ShoreCallRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Day \(record.day) · \(record.port)").font(.headline)
            if record.booked > 0 { Text("\(record.served)/\(record.booked) on tour · \(record.rating)/100") }
            Text("Hold \(record.held) min · $\(record.bill) quoted").foregroundStyle(WakeInk.muted)
        }.font(.subheadline)
    }
}
