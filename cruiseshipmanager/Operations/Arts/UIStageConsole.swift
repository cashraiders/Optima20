import SwiftUI

struct ArtsPicker<T: CaseIterable & RawRepresentable & Hashable>: View where T.RawValue == String {
    let title: String
    @Binding var choice: T
    init(_ title: String, _ choice: Binding<T>) {
        self.title = title
        _choice = choice
    }
    var body: some View {
        Picker(title, selection: $choice) {
            ForEach(Array(T.allCases), id: \.self) { Text($0.rawValue).tag($0) }
        }
    }
}

extension View {
    func artsDesk(_ name: String) -> some View {
        listStyle(.insetGrouped).scrollContentBackground(.hidden).background(WakeInk.paper)
            .tint(WakeInk.orange).navigationTitle(name).navigationBarTitleDisplayMode(.inline)
    }
}

struct StageConsole: View {
    @Binding var station: StageStation
    let voyage: WakeVoyage
    var body: some View {
        let run = station.night(voyage)
        List {
            headline(run)
            bill(run)
            production(run)
            frontDesk(run)
            planning()
            expenses(run)
        }.scrollContentBackground(.hidden).background(WakeInk.paper).tint(WakeInk.orange)
    }

    private func headline(_ run: StageNight) -> some View {
        Section {
            let review = run.review()
            WakeWorkingHeader(mark: "Company  /  Day \(voyage.day)", title: review.show.rawValue,
                              detail: review.notice())
            ForEach(run.call.warnings(plan: station.plan, cast: run.cast), id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(WakeInk.orange)
            }
        }.listRowBackground(WakeInk.surface)
    }

    private func bill(_ run: StageNight) -> some View {
        Section("Playbill") {
            ArtsPicker("Show", $station.plan.show)
            ArtsPicker("Curtain", $station.plan.time)
            ArtsPicker("House", $station.plan.venue)
            NavigationLink { program(run) } label: { Label("Call sheet", systemImage: "clock") }
                .accessibilityIdentifier("stage.call")
        }
    }

    private func program(_ run: StageNight) -> some View {
        List {
            weather(run)
            rehearsal(run)
            Section("Schedule") {
                ForEach(run.call.timeline(plan: station.plan), id: \.0) { cue in
                    LabeledContent(cue.1, value: String(format: "%02d:%02d", cue.0 / 60, cue.0 % 60))
                }
                ShareLink(item: run.cueSheet()) { Label("Share call sheet", systemImage: "square.and.arrow.up") }
            }
        }.artsDesk("Call sheet")
    }

    private func weather(_ run: StageNight) -> some View {
        let air = run.call.weather
        return Section(air.outlook()) {
            LabeledContent("Wind", value: "\(air.wind) kn")
            LabeledContent("House", value: run.call.venue?.rawValue ?? "Closed")
            Toggle("Move indoors if wet or windy", isOn: $station.plan.fallback)
            Text("Promenade closes at 22 kn, 60% rain or below 13°C. Indoor moves use the Compass room.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func rehearsal(_ run: StageNight) -> some View {
        Section("Rehearsal · \(run.readiness)% ready") {
            Stepper("\(station.plan.rehearsal) min requested", value: $station.plan.rehearsal, in: 0...120, step: 15)
                .accessibilityIdentifier("stage.rehearsal")
            LabeledContent("Time available", value: "\(run.call.drill) min")
            Toggle("Talkback after each show", isOn: $station.plan.talk)
            Text("A cast discussion adds 25 minutes. Port explorers enjoy it, but a late finish deters families.").font(.footnote)
        }
    }

    private func production(_ run: StageNight) -> some View {
        Section("Backstage") {
            NavigationLink { company(run) } label: { Label("Casting & rest", systemImage: "person.3") }
            NavigationLink { equipment(run) } label: { Label("Technical desk", systemImage: "lightbulb") }
        }
    }

    private func company(_ run: StageNight) -> some View {
        let closing = run.forecastStrain(station.company)
        return List {
            Section("Casting · \(run.cast.points / 4)/100") {
                ForEach(StageRole.allCases, id: \.self) { role in rolePicker(role, run) }
                ArtsPicker("Coach", $station.company.coaching)
                Toggle("Recovery session · $10", isOn: $station.company.care)
            }
            Section("Company · strain now → close") {
                ForEach(station.company.fatigueOrder(), id: \.self) { person in
                    NavigationLink { profile(person, run) } label: { strain(person, closing) }
                }
            }
            Text("Fixed roles and rest requests apply for one day. Swap an artist into another role to trade their assignments.")
        }.artsDesk("Casting & rest")
    }

    private func rolePicker(_ role: StageRole, _ run: StageNight) -> some View {
        let binding = Binding(get: { station.company.requests[role] }, set: { station.company.request($0, as: role) })
        let lead = role == station.plan.show.brief().lead
        return Picker(role.rawValue + (lead ? " · lead" : ""), selection: binding) {
            Text("Auto · \(run.cast.members[role]?.rawValue ?? "vacant")").tag(StageArtist?.none)
            ForEach(StageArtist.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
        }
    }

    private func strain(_ person: StageArtist, _ closing: StageCompany) -> some View {
        let before = station.company.people[person]
        return LabeledContent(person.rawValue + (before?.rest == true ? " · rest" : ""),
                              value: "\(before?.strain ?? 0) → \(closing.people[person]?.strain ?? 0)")
    }

    private func profile(_ person: StageArtist, _ run: StageNight) -> some View {
        let member = station.company.people[person]
        return List {
            Section("Ability · base + lessons") {
                ForEach(StageRole.allCases, id: \.self) { role in
                    LabeledContent(role.rawValue, value: "\(person.aptitude(role)) + \(member?.lessons[role] ?? 0)")
                }
            }
            Section(run.cast.role(of: person)?.rawValue ?? "Off stage") {
                Toggle("Rest this watch", isOn: Binding(get: { member?.rest ?? false },
                       set: { station.company.dayOff(person, enabled: $0) }))
                if let sub = station.company.relief(person, cast: run.cast, plan: station.plan) {
                    Button("Rest and call \(sub.rawValue)") { station.castRelief(person, on: run) }
                }
            }
        }.artsDesk(person.rawValue)
    }

    private func equipment(_ run: StageNight) -> some View {
        List {
            Section("Technical quality · \(run.rig.output(station.plan.show, hands: run.call.hands))%") {
                Stepper("\(station.rig.lamps) lighting banks", value: $station.rig.lamps, in: 1...4)
                Toggle("Captions", isOn: $station.rig.captions)
                Toggle("Extra technicians", isOn: $station.rig.extraTech)
                LabeledContent("Setup", value: "\(run.call.setup) min")
            }
            service(run)
            StageRepairTrial(station: $station, voyage: voyage)
        }.artsDesk("Technical desk")
    }

    private func service(_ run: StageNight) -> some View {
        var next = station.rig
        next.strike(station.plan.show, runs: run.call.starts.count)
        let due = station.rig.repairList(show: station.plan.show, runs: run.call.starts.count)
        return Section("Condition · after service → close") {
            ForEach(StageEquipment.allCases, id: \.self) { part in
                LabeledContent(part.rawValue, value: "\(station.rig.condition(part))% → \(next.condition(part))%")
            }
            Picker("Service", selection: $station.rig.repair) {
                Text("None").tag(StageEquipment?.none)
                ForEach(StageEquipment.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }
            if let first = due.first { Text("Most exposed before service · \(first.rawValue)") }
        }
    }

    private func frontDesk(_ run: StageNight) -> some View {
        Section("Audience") {
            NavigationLink { StageBoxOffice(station: $station, voyage: voyage) } label: {
                Label("Reservations & seating", systemImage: "ticket")
            }.accessibilityIdentifier("stage.seating")
            NavigationLink { campaigns() } label: { Label("Promote the show", systemImage: "megaphone") }
            NavigationLink { StageReviewPage(review: run.review()) } label: {
                Label("Audience forecast", systemImage: "star")
            }
        }
    }

    private func campaigns() -> some View {
        List {
            Section("Reach") {
                ArtsPicker("Channel", $station.tickets.channel)
                Picker("Focus", selection: $station.tickets.focus) {
                    Text("All guests").tag(HotelParty?.none)
                    ForEach(HotelParty.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }
                ForEach(HotelParty.allCases) { party in
                    LabeledContent(party.rawValue, value: "+\(station.tickets.campaign(party)) interest")
                }
            }
            Section("Compare channels · full quote") {
                ForEach(station.campaignOptions(voyage), id: \.0) { item in
                    Button { station.tickets.channel = item.0 } label: {
                        LabeledContent(item.0.rawValue, value: "\(item.1.seats) seated · $\(item.1.expense)")
                    }
                }
            }
        }.artsDesk("Promotion")
    }

    private func planning() -> some View {
        Section("Tour") {
            NavigationLink { StageSearch(station: $station, voyage: voyage) } label: {
                Label("Compare 72 bills", systemImage: "rectangle.3.group")
            }.accessibilityIdentifier("stage.compare")
            NavigationLink { StageCalendar(station: $station, voyage: voyage) } label: {
                Label("Tour calendar", systemImage: "calendar")
            }
            if !station.log.isEmpty {
                NavigationLink { StageHistory(season: StageSeason(records: station.log)) } label: {
                    Label("Press book", systemImage: "newspaper")
                }.accessibilityIdentifier("stage.history")
            }
        }
    }

    private func expenses(_ night: StageNight) -> some View {
        Section("Today's quote") {
            ForEach(night.expenses(), id: \.0) { pair in
                LabeledContent(pair.0, value: WakeWorkingFormat.dollars(pair.1))
            }
        }
    }
}

struct StageRepairTrial: View {
    @Binding var station: StageStation
    let voyage: WakeVoyage
    @State private var cap = 600
    @State private var result: String?
    var body: some View {
        Section("Service trial") {
            Stepper("Remaining tour · $\(cap)", value: $cap, in: 100...2500, step: 100)
            Button("Optimize quality within target") {
                station.maintenance(voyage, reserve: cap)
                result = station.rig.repair?.rawValue ?? "No affordable improvement"
            }
            if let result { Text("Last trial · \(result)") }
        }
    }
}
