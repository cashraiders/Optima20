import SwiftUI

struct StageBoxOffice: View {
    @Binding var station: StageStation
    let voyage: WakeVoyage
    var body: some View {
        let run = station.night(voyage)
        List {
            NavigationLink { StagePassDesk(station: $station, voyage: voyage) } label: {
                Label("Season passes", systemImage: "person.crop.rectangle.stack")
            }
            allocation()
            Section("Priority · first to last") {
                ForEach(station.tickets.priority) { party in
                    NavigationLink { window(party, run) } label: { legend(party, run) }
                }
            }
            if run.houses.isEmpty { Text("Rehearsal has no ticket sales.") }
            ForEach(run.houses) { house in chart(house) }
        }.artsDesk("Box office")
    }

    private func allocation() -> some View {
        Section {
            Toggle("Keep cabins together", isOn: $station.tickets.together)
            Toggle("Offer other rows", isOn: $station.tickets.fillGaps)
            Button("Share holds by demand") { station.matchHolds(voyage) }
            Button("Release all holds") { station.tickets.holds.removeAll() }
        } header: { Text("Hold seats for one day") } footer: {
            Text("Each show releases unused holds to walk-ins. Automatic holds use the busiest curtain.")
        }
    }

    private func window(_ party: HotelParty, _ run: StageNight) -> some View {
        let preference = Binding(get: { station.tickets.preference(party) }, set: { station.tickets.preferred[party] = $0 })
        return List {
            Section {
                Stepper("\(station.tickets.holds[party, default: 0]) held per show",
                        value: Binding(get: { station.tickets.holds[party, default: 0] }, set: { station.tickets.holds[party] = $0 }), in: 0...32)
                ArtsPicker("Preference", preference)
                Button("Move to front of queue") { station.tickets.promote(party) }
            }
            ForEach(run.houses) { house in statement(party, house) }
        }.artsDesk(party.rawValue)
    }

    private func statement(_ party: HotelParty, _ house: StageHouse) -> some View {
        Section("Curtain " + String(format: "%02d:%02d", house.start / 60, house.start % 60)) {
            let held = house.reserved[party, default: 0]
            LabeledContent("Requests", value: String(house.demand[party, default: 0]))
            LabeledContent("Members", value: String(house.members[party, default: 0]))
            LabeledContent("Used holds", value: String(held))
            LabeledContent("Walk-ins", value: String(house.admitted(party) - held - house.members[party, default: 0]))
            LabeledContent("Wait list", value: String(house.waiting(party)))
        }
    }

    private func hue(_ party: HotelParty?) -> Color {
        switch party {
        case .families: WakeInk.teal
        case .explorers: WakeInk.orange
        case .couples: WakeInk.navy
        case .leisure: WakeInk.waterline
        case nil: WakeInk.line
        }
    }

    private func legend(_ party: HotelParty, _ run: StageNight) -> some View {
        let count = run.houses.reduce(0) { $0 + $1.admitted(party) }
        return Label {
            LabeledContent(party.rawValue, value: "\(count)")
        } icon: { Image(systemName: party.symbol).foregroundStyle(hue(party)) }
    }

    private func chart(_ house: StageHouse) -> some View {
        let time = String(format: "%02d:%02d", house.start / 60, house.start % 60)
        return Section("\(time) · \(house.remaining()) of \(house.capacity) free") {
            ForEach(StageZone.allCases, id: \.self) { zone in
                VStack(alignment: .leading) {
                    LabeledContent(zone.rawValue, value: "\(house.free(zone)) free")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 14), spacing: 5)], spacing: 5) {
                        ForEach(Array(house.seatedOrder(zone).enumerated()), id: \.offset) { _, party in
                            RoundedRectangle(cornerRadius: 4).fill(hue(party)).frame(height: 16)
                        }
                    }.accessibilityHidden(true)
                }
            }
        }
    }
}

struct StageReviewPage: View {
    let review: StageReview
    var body: some View {
        List {
            summary()
            ForEach(HotelParty.allCases) { party in verdict(party) }
            ShareLink(item: review.pressLine()) { Label("Share review", systemImage: "square.and.arrow.up") }
        }.artsDesk(review.show.rawValue)
    }

    private func summary() -> some View {
        Section("Day \(review.day)") {
            Text(review.notice())
            LabeledContent("Performance quality", value: "\(review.quality)%")
            LabeledContent("Prepared", value: "\(review.prepared)%")
            LabeledContent("Quote", value: "$\(review.expense) · \(WakeWorkingFormat.signedMood(review.mood))")
        }
    }

    private func verdict(_ party: HotelParty) -> some View {
        Section(party.rawValue) {
            let score = review.ratings[party, default: 0]
            LabeledContent(review.appraisal(party), value: "\(score)%")
            ProgressView(value: Double(score), total: 100).tint(WakeInk.teal)
            LabeledContent("Admitted", value: "\(review.audience[party, default: 0]) / \(review.demand[party, default: 0])")
        }
    }
}

struct StageSearch: View {
    @Binding var station: StageStation
    let voyage: WakeVoyage
    @Environment(\.dismiss) private var dismiss
    @State private var goal = StageGoal.seats
    @State private var venue: StageVenue?
    @State private var cap = 180
    @State private var efficient = true
    @State private var results: [StageBid] = []

    var body: some View {
        let items = filtered()
        List {
            criteria()
            Section("\(items.count) results · tap to adopt") {
                ForEach(items) { bid in
                    Button { station.plan = bid.program; dismiss() } label: { card(bid) }
                }
                if items.isEmpty { Text("Raise the limit or check the cast and crew.") }
            }
        }.artsDesk("Compare bills").task {
            let trial = station, route = voyage
            results = await Task.detached(priority: .userInitiated) {
                trial.compare(route, goal: .seats, room: nil)
            }.value
        }
    }

    private func criteria() -> some View {
        Section {
            ArtsPicker("Rank by", $goal)
            Picker("House", selection: $venue) {
                Text("Any").tag(StageVenue?.none)
                ForEach(StageVenue.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }
            Stepper("Quote up to $\(cap)", value: $cap, in: 10...180, step: 10)
            Toggle("Hide inferior bills", isOn: $efficient)
        } footer: {
            Text("Hide bills outperformed on attendance, reviews, cost or strain without gaining elsewhere. Only shows with guests qualify.")
        }
    }

    private func filtered() -> [StageBid] {
        let pool = results.filter { (venue == nil || $0.program.venue == venue) && $0.report.expense <= cap && $0.report.seats > 0 }
        let visible = efficient ? station.shortlist(pool, cap: cap) : pool
        return visible.sorted { $0.better($1, goal: goal) }
    }

    private func card(_ item: StageBid) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.program.show.rawValue).font(.headline)
            Text(item.program.venue.rawValue + " · " + item.program.time.rawValue)
            Text("\(item.report.seats) seated · \(item.report.weightedRating())% · $\(item.report.expense) · \(item.strain) strain")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }
}

struct StageCalendar: View {
    @Binding var station: StageStation
    let voyage: WakeVoyage
    var body: some View {
        let season = station.previewTour(voyage)
        List {
            controls()
            forecast(season)
            ForEach(season.records) { day in selection(day) }
        }.artsDesk("Tour calendar")
    }

    private func controls() -> some View {
        Section("Future shows") {
            Toggle("Rotate unbooked days", isOn: $station.plan.rotation)
            Button("Replace dates with rotating bill") { station.fillTour(voyage) }
            Button("Release future dates") { station.tour.removeAll() }
        }
    }

    private func forecast(_ season: StageSeason) -> some View {
        Section {
            LabeledContent("Admissions", value: "\(season.attendance())")
            LabeledContent("Tour quotes", value: "$\(season.expense(per: false))")
        } header: { Text("Rolling estimate") } footer: {
            Text("Rehearsal, lighting wear and fatigue carry forward. The other desks and current mood stay fixed.")
        }
    }

    private func selection(_ day: StageReview) -> some View {
        let chosen = Binding<StageShow?>(get: { day.day == voyage.day ? station.plan.show : station.tour[day.day] },
                                        set: { station.setBill($0, day: day.day, voyage: voyage) })
        return Section("Day \(day.day)") {
            Picker("Billing", selection: chosen) {
                if day.day > voyage.day { Text("Automatic").tag(StageShow?.none) }
                ForEach(StageShow.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }
            NavigationLink { StageReviewPage(review: day) } label: { Text(day.notice()) }
        }
    }
}

struct StageHistory: View {
    let season: StageSeason
    @State private var misses = false
    var body: some View {
        List {
            totals()
            Section("By audience") { ForEach(HotelParty.allCases) { party in segment(party) } }
            Section("Performances") {
                Toggle("Unserved requests only", isOn: $misses)
                ForEach(misses ? season.soldOut() : season.records) { record in
                    NavigationLink { StageReviewPage(review: record) } label: {
                        Text("Day \(record.day) · \(record.notice())")
                    }
                }
            }
            ShareLink(item: season.journal()) { Label("Share press book", systemImage: "square.and.arrow.up") }
        }.artsDesk("Press book")
    }

    private func totals() -> some View {
        Section("Across the voyage") {
            LabeledContent("Admissions", value: "\(season.attendance())")
            LabeledContent("Best positive run", value: "\(season.streak()) days")
            if season.attendance() > 0 {
                LabeledContent("Quote per 100 guests", value: "$\(season.expense(per: true))")
            }
        }
    }

    private func segment(_ party: HotelParty) -> some View {
        VStack(alignment: .leading) {
            Label(party.rawValue, systemImage: party.symbol).font(.headline)
            Text("\(season.attendance(party)) admitted · \(season.lost(party)) missed")
            if let best = season.favorite(party) {
                Text("Favorite · \(best.show.rawValue)").foregroundStyle(WakeInk.teal)
            }
        }
    }
}

struct StagePassDesk: View {
    @Binding var station: StageStation
    let voyage: WakeVoyage
    var body: some View {
        let days = station.subscriptionForecast(voyage)
        List {
            policy()
            Section("Passes by audience") {
                ForEach(HotelParty.allCases) { group in
                    NavigationLink { page(group) } label: { summary(group) }
                }
            }
            if let first = days.first, !first.atRisk().isEmpty { outreach(first) }
            remaining(days)
        }.artsDesk("Season passes")
    }

    private func policy() -> some View {
        Section {
            Toggle("Prefer front rows for members", isOn: $station.membership.reserveFront)
            Toggle("Retention calls · $8", isOn: $station.membership.outreach)
            Button("Offer passes for past misses") { station.rewardAudience(voyage) }
                .disabled(!station.log.contains { $0.queue > 0 })
        } header: { Text("16 passes per day") } footer: {
            Text("Members use individual tickets before holds at the first performance. A missed guarantee costs $2. Follow-up calls recover half the cancellations. Rehearsals skip ticketing.")
        }
    }

    private func summary(_ party: HotelParty) -> some View {
        VStack(alignment: .leading) {
            Label(party.rawValue, systemImage: party.symbol)
            Text(station.membership.allocation(party, day: voyage.day))
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func page(_ party: HotelParty) -> some View {
        let count = Binding(get: { station.membership.counts[party, default: 0] }, set: {
            station.membership.issue($0, to: party, through: station.membership.expiry[party] ?? voyage.days, voyage: voyage)
        })
        let expiry = Binding(get: { station.membership.expiry[party] ?? voyage.days }, set: {
            station.membership.issue(count.wrappedValue, to: party, through: $0, voyage: voyage)
        })
        let limit = station.membership.ceiling(for: party, voyage: voyage)
        return List {
            Section("Pass allocation") {
                Stepper("\(count.wrappedValue) of \(limit) available", value: count, in: 0...limit)
                if count.wrappedValue > 0 {
                    Stepper("Until day \(expiry.wrappedValue)", value: expiry, in: voyage.day...voyage.days)
                    Button("Release passes") { count.wrappedValue = 0 }
                }
            }
            admission(party)
        }.artsDesk(party.rawValue)
    }

    private func admission(_ party: HotelParty) -> some View {
        let run = station.night(voyage)
        return Section("First curtain") {
            LabeledContent("Admitted as members", value: String(run.houses.first?.members[party] ?? 0))
            LabeledContent("Unfilled", value: String(station.membership.missed(party, houses: run.houses)))
            LabeledContent("Likely to stay", value: String(station.membership.retained(party, review: run.review(), houses: run.houses)))
        }
    }

    private func outreach(_ day: StageRenewal) -> some View {
        Section("Cancellations likely") {
            Text(day.followUp())
            ShareLink(item: day.followUp()) { Label("Share follow-up list", systemImage: "square.and.arrow.up") }
        }
    }

    private func remaining(_ days: [StageRenewal]) -> some View {
        Section("Membership outlook") {
            ForEach(days, id: \.report.day) { item in
                let current = item.expected(item.report.day)
                let next = item.expected(item.report.day + 1)
                LabeledContent("Day \(item.report.day)", value: "\(current) today · \(next) continuing")
            }
        }
    }
}
