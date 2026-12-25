import SwiftUI

struct ClubConsole: View {
    @Binding var station: ClubStation
    let voyage: WakeVoyage
    var body: some View {
        let run = station.simulate(voyage)
        List {
            banner(run)
            desks()
            turnout(run)
            ledger(run)
        }.scrollContentBackground(.hidden).background(WakeInk.paper).tint(WakeInk.orange)
    }

    private func banner(_ run: ClubDay) -> some View {
        let sheet = run.record(voyage, league: station.league)
        return Section {
            WakeWorkingHeader(mark: "Sports club  /  Day \(voyage.day)", title: run.day.inside ? "Indoor studio" : "Open court",
                              detail: sheet.headline())
            ForEach(run.day.findings(station.league), id: \.self) {
                Label($0, systemImage: "info.circle").foregroundStyle(WakeInk.orange)
            }
        }.listRowBackground(WakeInk.surface)
    }

    private func desks() -> some View {
        Section("Clubhouse") {
            NavigationLink { ClubGrounds(station: $station, voyage: voyage) } label: {
                Label("Match schedule", systemImage: "calendar")
            }.accessibilityIdentifier("club.schedule")
            NavigationLink { ClubFixtures(station: $station, voyage: voyage) } label: {
                Label("League & teams", systemImage: "sportscourt")
            }.accessibilityIdentifier("club.league")
            NavigationLink { ClubCoaching(station: $station, voyage: voyage) } label: {
                Label("Coaches & clinics", systemImage: "figure.walk")
            }.accessibilityIdentifier("club.coaches")
            NavigationLink { ClubStores(station: $station, voyage: voyage) } label: {
                Label("Equipment locker", systemImage: "shippingbox")
            }
            NavigationLink { ClubCompare(station: $station, voyage: voyage) } label: {
                Label("Compare tournaments", systemImage: "chart.bar")
            }
            if !station.log.isEmpty {
                NavigationLink { ClubHistory(station: station, voyage: voyage) } label: {
                    Label("Awards & results", systemImage: "trophy")
                }.accessibilityIdentifier("club.history")
            }
        }
    }

    private func turnout(_ run: ClubDay) -> some View {
        Section("Players · \(run.reached().count) of 30 active") {
            ForEach(ClubAge.allCases, id: \.self) { age in
                LabeledContent(age.rawValue, value: "\(run.byAge(age))/10")
            }
            LabeledContent("Clinic and match", value: String(run.doubleDuty().count))
            Button("Prioritize unserved players") { station.widenAccess(voyage) }
            Text("Sets balanced starts, clears old invitations and offers clinics to players left out today.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func ledger(_ run: ClubDay) -> some View {
        Section("Draft expense") {
            ForEach(run.expenses, id: \.0) { item in
                LabeledContent(item.0, value: WakeWorkingFormat.dollars(item.1))
            }
            Text("The total quote is capped at $180. Equipment orders wait for the next port.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }
}

struct ClubGrounds: View {
    @Binding var station: ClubStation
    let voyage: WakeVoyage
    var body: some View {
        let run = station.simulate(voyage)
        List {
            venue(run.day)
            court()
            stands(run)
            NavigationLink { ClubCalendar(station: $station, voyage: voyage) } label: {
                Label("Season calendar", systemImage: "list.bullet.rectangle")
            }
        }.artsDesk("Match schedule")
    }

    private func venue(_ day: ClubConditions) -> some View {
        Section(day.air.outlook()) {
            ArtsPicker("Location", $station.plan.ground)
            LabeledContent("Deck conditions", value: "\(day.air.wind) kn · \(day.air.warmth)°C · \(day.air.rain)% rain")
            Toggle("Canopy for light rain", isOn: $station.plan.canopy)
            Toggle("Hire one extra hand", isOn: $station.plan.extraCrew)
            LabeledContent("Pool crew", value: "\(day.poolHands)")
            Text(day.usable ? "Clinics can open." : "Check weather and staffing before opening.")
                .foregroundStyle(day.usable ? WakeInk.teal : WakeInk.orange)
        }
    }

    private func court() -> some View {
        Section("League · 90 min") {
            Toggle("Run a full round", isOn: $station.league.play)
            if station.league.play {
                ArtsPicker("Sport", $station.league.game)
                Toggle("Start at 17:00 instead of 19:00", isOn: $station.plan.earlyGame)
                    .accessibilityIdentifier("club.early")
                Picker("Featured team", selection: $station.league.showcase) {
                    Text("No spotlight").tag(ClubTeam?.none)
                    ForEach(ClubTeam.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                }
                if let pair = station.marquee() {
                    Button("Feature closest pair · \(pair.banner())") { station.league.showcase = pair.home }
                }
            }
        }
    }

    private func stands(_ run: ClubDay) -> some View {
        Section("Spectators") {
            Stepper("\(station.plan.spectatorRows) rows", value: $station.plan.spectatorRows, in: 0...5)
            Toggle("Relay to the lounge", isOn: $station.plan.broadcast)
            LabeledContent("Expected audience", value: "\(run.audience) of \(run.demand)")
            Text("An overlapping stage show reduces demand. Indoor rows fit four guests. Outdoors each row fits seven.")
                .font(.footnote)
        }
    }
}

struct ClubCalendar: View {
    @Binding var station: ClubStation
    let voyage: WakeVoyage
    var body: some View {
        let tour = station.forecast(voyage, days: voyage.days)
        List {
            summary(tour)
            ForEach(tour.season.records) { day in entry(day) }
        }.artsDesk("Season calendar")
    }

    private func summary(_ tour: ClubTrial) -> some View {
        Section("Remaining days · $\(tour.season.totalQuote())") {
            Text(tour.impact())
            Button("Rotate sports after today") { station.rotate(voyage) }.disabled(voyage.day == voyage.days)
            Button("Clear future bookings") { station.card.removeAll() }.disabled(station.card.isEmpty)
            Text("An automatic match keeps the previous sport. Forecasts hold other services fixed.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func entry(_ day: ClubRecord) -> some View {
        let sport = Binding<ClubSport?>(get: { day.day == voyage.day ? station.league.game : station.card[day.day] },
                                        set: { station.setGame($0, on: day.day, voyage: voyage) })
        return Section("Day \(day.day) · \(day.indoors ? "Studio" : "Deck")") {
            Picker("Sport", selection: sport) {
                if day.day != voyage.day { Text("Automatic").tag(ClubSport?.none) }
                ForEach(ClubSport.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }
            Text(day.headline())
        }
    }
}

struct ClubStores: View {
    @Binding var station: ClubStation
    let voyage: WakeVoyage

    var body: some View {
        let run = station.simulate(voyage)
        List {
            orders(run.day)
            ForEach(ClubSport.allCases, id: \.self) { sport in stock(sport, run) }
        }.artsDesk("Equipment locker")
    }

    private func orders(_ day: ClubConditions) -> some View {
        Section(day.port ? "Delivery today" : "Awaiting port") {
            Picker("Repair up to four", selection: $station.kit.repair) {
                Text("None").tag(ClubSport?.none)
                ForEach(ClubSport.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }
            Button("Fit orders to scheduled use") {
                station.kit.prepare(station.league, lessons: station.academy.lessons)
            }
            Text("Storage holds 18 kits per sport, including damaged stock. Unfilled orders expire on arrival.")
                .font(.footnote)
        }
    }

    private func stock(_ sport: ClubSport, _ run: ClubDay) -> some View {
        let quantity = Binding(get: { station.kit.buy[sport, default: 0] }, set: { station.kit.buy[sport] = $0 })
        let ready = run.day.equipment[sport, default: 0]
        let loss = station.kit.drain(sport, sessions: run.sessions, games: run.games)
        return Section(sport.rawValue) {
            LabeledContent("Damaged", value: "\(station.kit.damage[sport, default: 0])")
            Stepper("Order \(quantity.wrappedValue)", value: quantity, in: 0...8)
            LabeledContent("Receiving", value: "\(station.kit.receive(sport, port: run.day.port))")
            LabeledContent("Ready → close", value: "\(ready) → \(max(0, ready - loss))")
            LabeledContent("Delivery & repair", value: "$\(station.kit.price(sport, port: run.day.port))")
        }
    }
}

struct ClubCompare: View {
    @Binding var station: ClubStation
    let voyage: WakeVoyage
    @State private var goal = ClubObjective.cheer
    @State private var days = 3
    @State private var options: [ClubTrial] = []
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            criteria()
            if options.isEmpty { ProgressView("Comparing fixtures") }
            Section("Adopt a venue and starting sport") {
                ForEach(options.sorted { $0.beats($1, goal: goal) }) { choice in
                    Button { apply(choice) } label: { choiceCard(choice) }
                }
            }
        }.artsDesk("Compare tournaments").task(id: days) { await compute() }
    }

    private func criteria() -> some View {
        let limit = voyage.days - voyage.day + 1
        return Section {
            ArtsPicker("Rank by", $goal)
            Stepper("Up to \(days) days", value: $days, in: 1...14)
            Text("Forecast period · \(min(days, limit)) days. Future bookings override the starting sport.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func apply(_ choice: ClubTrial) {
        station.plan = choice.plan
        station.league.game = choice.game
        dismiss()
    }

    private func compute() async {
        let draft = station, route = voyage, horizon = days
        options = []
        let values = await Task.detached(priority: .userInitiated) { draft.options(route, days: horizon) }.value
        if !Task.isCancelled { options = values }
    }

    private func choiceCard(_ choice: ClubTrial) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            LabeledContent(choice.game.rawValue, value: "$\(choice.season.totalQuote())").font(.headline)
            Text(choice.plan.ground.rawValue)
            Text(choice.impact()).font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }
}
