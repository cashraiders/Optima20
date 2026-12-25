import SwiftUI

struct ClubFixtures: View {
    @Binding var station: ClubStation
    let voyage: WakeVoyage
    var body: some View {
        let run = station.simulate(voyage)
        let season = ClubSeason(records: station.log)
        List {
            policy(run)
            Section("Round \(station.rounds + 1) · projected scores") {
                ForEach(ClubPair.fixtures(station.rounds)) { pair in fixture(pair, run, season) }
            }
            teams(season)
            if !season.games.isEmpty {
                ShareLink(item: season.podium()) { Label("Share leaders", systemImage: "square.and.arrow.up") }
            }
        }.artsDesk("League & teams")
    }

    private func policy(_ day: ClubDay) -> some View {
        Section("Lineups") {
            ArtsPicker("Selection", $station.league.selection)
            Stepper("Group recovery · \(station.plan.coolDown) min", value: $station.plan.coolDown, in: 0...45, step: 15)
            LabeledContent("Closing fatigue ≥ 78", value: "\(day.risks(78).count)")
            Button("Rest players starting at 60+ fatigue") { station.league.giveRespite(station.players, threshold: 60) }
            Button("Clear today's bench") { station.league.bench.removeAll() }.disabled(station.league.bench.isEmpty)
            Text("Rest replaces today's bench and sits up to two players per team. Resting captains release their role.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func fixture(_ pair: ClubPair, _ day: ClubDay, _ season: ClubSeason) -> some View {
        let match = day.games.first { $0.pair == pair }
        return VStack(alignment: .leading, spacing: 6) {
            Text(match?.scorecard() ?? pair.banner()).font(.headline)
            if match == nil { Text("Round held").foregroundStyle(WakeInk.orange) }
            if let last = season.matchDay(pair) {
                Text("Previous · \(last.scorecard())").font(.footnote)
            }
        }
    }

    private func teams(_ season: ClubSeason) -> some View {
        let table = season.table()
        return Section("Standings · before this round") {
            ForEach(table) { standing in
                NavigationLink { ClubTeamPage(station: $station, voyage: voyage, team: standing.team) } label: {
                    VStack(alignment: .leading) {
                        Text(standing.standingLine())
                        Text(standing.team.form(season.games)).font(WakeInk.instrument).foregroundStyle(WakeInk.teal)
                    }
                }.accessibilityIdentifier("club.team." + standing.team.rawValue)
            }
            Text("Three points per win, one per draw. Ties use margin, points scored, then name.")
                .font(.footnote)
        }
    }
}

struct ClubTeamPage: View {
    @Binding var station: ClubStation
    let voyage: WakeVoyage
    let team: ClubTeam
    var body: some View {
        let day = station.simulate(voyage)
        let season = ClubSeason(records: station.log)
        List {
            captain(day)
            Section("Team card") {
                ForEach(team.roster(), id: \.self) { id in player(id, day) }
            }
            if !season.games.isEmpty {
                record(season)
                meetings(season)
            }
        }.artsDesk(team.rawValue)
    }

    private func captain(_ day: ClubDay) -> some View {
        let call = day.games.first { $0.includes(team) }
        let starters = call?.players.filter(team.roster().contains) ?? []
        let names = starters.map { station.players[$0].badge() }
        let pin = Binding(get: { station.league.captains[team] }, set: { station.league.captain($0, for: team) })
        return Section("Starting three") {
            Text(names.isEmpty ? "No fixture" : names.joined(separator: " · "))
            Picker("Captain", selection: pin) {
                Text("Automatic").tag(Int?.none)
                ForEach(team.roster(), id: \.self) { Text(station.players[$0].badge()).tag(Optional($0)) }
            }
            Text("The captain starts first and adds focus to team strength.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func player(_ id: Int, _ day: ClubDay) -> some View {
        let current = station.players[id]
        let bench = Binding(get: { station.league.bench.contains(id) }, set: { station.league.rest(id, enabled: $0) })
        return VStack(alignment: .leading) {
            NavigationLink { ClubProfile(station: $station, voyage: voyage, id: id) } label: {
                LabeledContent(current.badge(), value: "\(current.fatigue) → \(day.members[id].fatigue) fatigue")
            }
            Toggle("Bench for match", isOn: bench).buttonStyle(.borderless).disabled(!bench.wrappedValue && !station.league.canBench(id))
        }
    }

    private func record(_ season: ClubSeason) -> some View {
        let table = season.table()
        return Section("Form · \(season.pointsPerRound(team))") {
            LabeledContent("Current winning run", value: "\(team.hotStreak(season.games))")
            LabeledContent("Places recovered", value: "\(season.comeback(team))")
            if let leader = table.first, let row = table.first(where: { $0.team == team }) {
                Text(row.path(to: leader, remaining: voyage.days - voyage.day + 1))
            }
        }
    }

    private func meetings(_ season: ClubSeason) -> some View {
        Section("Head to head") {
            ForEach(ClubTeam.allCases.filter { $0 != team }, id: \.self) { opponent in
                let result = season.rivalry(team, opponent: opponent)
                LabeledContent(opponent.rawValue, value: "\(result.won)W \(result.tied)D \(result.lost)L")
            }
        }
    }
}

struct ClubProfile: View {
    @Binding var station: ClubStation
    let voyage: WakeVoyage
    let id: Int

    var body: some View {
        let member = station.players[id]
        let day = station.simulate(voyage)
        List {
            overview(member)
            invitation(member, day)
            skills(day.members[id])
            Section("Match log") {
                ForEach(station.recent(id)) { match in Text("Day \(match.day) · \(match.scorecard())") }
                if member.starts == 0 { Text("No games played yet.") }
            }
        }.artsDesk(member.badge())
    }

    private func overview(_ member: ClubMember) -> some View {
        Section(member.age.rawValue) {
            LabeledContent("Specialty", value: member.specialty.rawValue)
            LabeledContent("Clinics", value: String(member.sessions))
            LabeledContent("Match wins", value: "\(member.wins) / \(member.starts)")
            LabeledContent("Fatigue", value: String(member.fatigue))
        }
    }

    private func invitation(_ member: ClubMember, _ day: ClubDay) -> some View {
        let lessons = station.academy.lessons
        let request = Binding<Int?>(get: { station.academy.invitations[id] }, set: { selected in
            station.academy.invite(id, to: lessons.first { $0.id == selected }, members: station.players)
        })
        return Section("Clinic invitation") {
            Picker("Priority", selection: request) {
                Text("Open list").tag(Int?.none)
                ForEach(lessons) { lesson in
                    Text(lesson.title()).tag(Optional(lesson.id)).disabled(!lesson.available(member))
                }
            }
            if let best = station.bestClinic(id) {
                Button("Invite to best fit · \(best.title())") { request.wrappedValue = best.id }
            }
            if let entry = day.sessions.first(where: { $0.attended.contains(id) }) {
                Text("Booked · \(entry.lesson.title()) · +\(entry.gain(member)) ability")
            } else {
                Text("No place. Check the age group, space and fatigue.").foregroundStyle(WakeInk.orange)
            }
        }
    }

    private func skills(_ closing: ClubMember) -> some View {
        let player = station.players[id]
        return Section("Today → close") {
            LabeledContent("Speed", value: "\(player.speed) → \(closing.speed)")
            LabeledContent("Touch", value: "\(player.touch) → \(closing.touch)")
            LabeledContent("Focus", value: "\(player.focus) → \(closing.focus)")
            ForEach(ClubSport.allCases, id: \.self) { sport in
                LabeledContent(sport.rawValue, value: "\(player.fitness(sport)) → \(closing.fitness(sport))")
            }
        }
    }
}

struct ClubCoaching: View {
    @Binding var station: ClubStation
    let voyage: WakeVoyage
    var body: some View {
        let run = station.simulate(voyage)
        List {
            coaches(run.day)
            Section("Daily clinics") {
                ArtsPicker("Queue", $station.academy.priority)
                ForEach(station.academy.lessons) { item in
                    NavigationLink { ClubClass(station: $station, voyage: voyage, index: item.id) } label: {
                        classLabel(item, run)
                    }.accessibilityIdentifier("club.class.\(item.id)")
                }
            }
            members(run)
        }.artsDesk("Coaches & clinics")
    }

    private func coaches(_ day: ClubConditions) -> some View {
        let loads = station.academy.coachLoads(day)
        return Section("Staff hours · fatigue now → close") {
            ForEach(ClubCoach.allCases, id: \.self) { coach in
                let work = loads[coach, default: 0]
                let before = station.academy.fatigue[coach, default: 0]
                LabeledContent(coach.rawValue, value: "\(work) min · \(before) → \(coach.recovery(work, starting: before))")
            }
            Button("Match coaches to classes") { station.academy.assignCoaches(day) }
        }
    }

    private func classLabel(_ item: ClubLesson, _ day: ClubDay) -> some View {
        let clinic = day.sessions.first { $0.id == item.id }
        return VStack(alignment: .leading, spacing: 5) {
            Text(item.title()).font(.headline)
            if let clinic {
                Text("\(clinic.attended.count)/\(clinic.limit) placed · \(clinic.satisfaction(station.players))% satisfied")
            } else { Text("Closed").foregroundStyle(WakeInk.muted) }
        }
    }

    private func members(_ day: ClubDay) -> some View {
        let active = day.reached()
        return Section("Open a player to issue an invitation") {
            ForEach(station.players) { member in
                NavigationLink { ClubProfile(station: $station, voyage: voyage, id: member.id) } label: {
                    LabeledContent(member.badge(), value: active.contains(member.id) ? member.age.rawValue : "Unserved")
                }
            }
        }
    }
}

struct ClubClass: View {
    @Binding var station: ClubStation
    let voyage: WakeVoyage
    let index: Int
    var body: some View {
        let lesson = station.academy.lessons[index]
        let report = station.simulate(voyage).sessions.first { $0.id == index }
        List {
            controls($station.academy.lessons[index])
            if let report {
                queue(report)
                Section("Training list") {
                    ForEach(report.attended, id: \.self) { id in
                        NavigationLink { ClubProfile(station: $station, voyage: voyage, id: id) } label: {
                            Text(station.players[id].badge())
                        }
                    }
                }
            }
        }.artsDesk(lesson.title())
    }

    private func controls(_ lesson: Binding<ClubLesson>) -> some View {
        Section {
            Toggle("Open class", isOn: lesson.open)
            ArtsPicker("Discipline", lesson.sport)
            ArtsPicker("Skill", lesson.level)
            ArtsPicker("Coach", lesson.coach)
            Picker("Group", selection: lesson.group) {
                Text("All ages").tag(ClubAge?.none)
                ForEach(ClubAge.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }
            Stepper("\(lesson.wrappedValue.minutes) min", value: lesson.minutes, in: 30...90, step: 15)
        }
    }

    private func queue(_ session: ClubSession) -> some View {
        let misses = session.misses(station.academy.invitations)
        return Section("Admission") {
            LabeledContent("Participants", value: "\(session.attended.count) / \(session.limit)")
            LabeledContent("Queue at start", value: "\(session.turned.count)")
            LabeledContent("Coaching quality", value: "\(session.coaching) / 30")
            if !misses.isEmpty {
                Text("Unfilled invitations · " + misses.map { station.players[$0].badge() }.joined(separator: ", "))
                    .foregroundStyle(WakeInk.orange)
            }
        }
    }
}

struct ClubHistory: View {
    let station: ClubStation
    let voyage: WakeVoyage
    @State private var prize = ClubPrize.victory
    @State private var age: ClubAge?
    @State private var sport: ClubSport?
    @State private var spread = 1

    var body: some View {
        let season = ClubSeason(records: station.log)
        List {
            awards()
            leaders()
            closeResults(season)
            reports(season)
        }.artsDesk("Awards & results")
    }

    private func awards() -> some View {
        Section("Club awards") {
            ArtsPicker("Award", $prize)
            Picker("Age bracket", selection: $age) {
                Text("All ages").tag(ClubAge?.none)
                ForEach(ClubAge.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }
            Text("Each category uses a points total. Equal scores go to the earlier membership number.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func leaders() -> some View {
        let medalists = station.medalists(prize, age: age)
        return Section("Top three") {
            ForEach(Array(medalists.prefix(3))) { player in
                LabeledContent(player.badge(), value: "\(player.accolade(prize)) points")
            }
            if let first = medalists.first {
                ShareLink(item: station.certificate(first, prize: prize, route: voyage.route)) {
                    Label("Share winner's certificate", systemImage: "square.and.arrow.up")
                }
            } else { Text("No qualifying appearances.") }
        }
    }

    private func closeResults(_ season: ClubSeason) -> some View {
        Section("Close finishes") {
            Stepper("Margin up to \(spread)", value: $spread, in: 0...10)
            ForEach(season.highlights(spread)) { game in Text("Day \(game.day) · \(game.scorecard())") }
        }
    }

    private func reports(_ season: ClubSeason) -> some View {
        Section("Bulletins") {
            Picker("Sport", selection: $sport) {
                Text("All days").tag(ClubSport?.none)
                ForEach(ClubSport.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }
            ForEach(season.watchList(sport)) { report in
                ShareLink(item: report.bulletin()) {
                    Label(report.bulletin(), systemImage: "square.and.arrow.up")
                }
            }
        }
    }
}
