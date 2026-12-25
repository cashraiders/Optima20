import SwiftUI
import Charts

struct HotelReviewPage: View {
    @Binding var station: HotelStation
    let voyage: WakeVoyage
    @State private var party = HotelParty.families

    var body: some View {
        let sheet = station.watchSheet(voyage)
        HotelPage("Guest reviews", detail: "Inspect this watch’s forecast and the actual service reports filed when previous watches closed.") {
            outlook(sheet)
            cohortRatings(sheet)
            invoice(sheet)
            if !station.reviews.isEmpty {
                ratingHistory()
                reportIndex()
            }
        }
    }

    private func outlook(_ sheet: HotelWatchSheet) -> some View {
        HotelBlock("Watch outlook") {
            HotelReading("Guest review", value: "\(sheet.meanRating) / 100")
            HotelReading("Shipboard mood effect", value: sheet.moodEffect().formatted(.number.sign(strategy: .always())))
            if let lowest = station.lowestCohort(in: sheet) {
                HotelReading("Lowest projected rating", value: lowest.rawValue)
            }
            NavigationLink { HotelRehearsalPage(station: $station, voyage: voyage) } label: {
                HotelRouteLabel("Compare service plans", symbol: "square.split.2x1", detail: "Rehearse room, family and port-day programs")
            }.accessibilityIdentifier("hotel.compare")
        }
    }

    private func cohortRatings(_ sheet: HotelWatchSheet) -> some View {
        HotelBlock("Passenger cohorts") {
            ForEach(HotelParty.allCases) { group in
                VStack(alignment: .leading, spacing: 4) {
                    let change = station.ratingChange(group, in: sheet)
                    let suffix = change.map { "   (\($0.formatted(.number.sign(strategy: .always()))))" } ?? ""
                    HotelReading(group.rawValue, value: "\(sheet.ratings[group] ?? 0)/100" + suffix)
                    Text(station.manifest.partyDescription(group, voyage: voyage)).font(.caption).foregroundStyle(WakeInk.muted)
                }
            }
        }
    }

    private func invoice(_ sheet: HotelWatchSheet) -> some View {
        HotelBlock("Service charges") {
            ForEach(sheet.expenseLines(), id: \.0) { item in HotelReading(item.0, value: "$\(item.1)") }
            Divider()
            HotelReading("Posted at close", value: "$\(sheet.invoice)")
            if sheet.rawCost > sheet.invoice {
                Text("The hotel charge is capped at $180 per watch.").font(.footnote).foregroundStyle(WakeInk.muted)
            }
        }
    }

    private func ratingHistory() -> some View {
        let samples = station.reviewTrend(party)
        return HotelBlock("Recorded trend") {
            HotelMenu("Party", options: HotelParty.allCases, selection: $party)
            Chart(station.reviews) { review in
                let score = review.ratings[party] ?? 0
                LineMark(x: .value("Day", review.day), y: .value("Review", score))
                PointMark(x: .value("Day", review.day), y: .value("Review", score))
            }
            .chartYScale(domain: 0...100).chartXScale(domain: 1...max(2, voyage.days))
            .foregroundStyle(WakeInk.teal).frame(height: 126)
            .accessibilityLabel("Recorded reviews for \(party.rawValue)")
            Text("Watches recorded · \(samples.count) · Low \(samples.min() ?? 0) · High \(samples.max() ?? 0)")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func reportIndex() -> some View {
        let totals = station.lifetimeTotals()
        return HotelBlock("Filed reports") {
            HotelReading("Total service expense", value: "$\(totals.expense)")
            HotelReading("Cabins serviced", value: "\(totals.cabins)")
            HotelReading("Program admissions", value: "\(totals.admissions)")
            ForEach(station.reviews.reversed()) { review in
                Divider()
                NavigationLink { HotelDayFolio(report: review) } label: {
                    HotelRouteLabel("Day \(review.day)", symbol: "doc.text", detail: "\(review.requests) guest requests completed · $\(review.cost)")
                }
            }
        }
    }
}

private struct HotelDayFolio: View {
    let report: HotelGuestReview

    var body: some View {
        HotelPage("Day \(report.day) report", detail: "Recorded guest-service delivery at the close of this watch.") {
            HotelBlock("Service delivered") {
                HotelReading("Cabins serviced", value: "\(report.cabins)")
                HotelReading("Requests completed", value: "\(report.requests)")
                HotelReading("Breakfast trays", value: "\(report.trays)")
                HotelReading("Program admissions", value: "\(report.admissions)")
                HotelReading("Additional expense", value: "$\(report.cost)")
                HotelReading("Mood effect", value: report.mood.formatted(.number.sign(strategy: .always())))
            }
            HotelBlock("Passenger reviews") {
                ForEach(HotelParty.allCases) { party in
                    HotelReading(party.rawValue, value: "\(report.ratings[party] ?? 0) / 100")
                }
            }
        }
    }
}

private struct HotelRehearsalPage: View {
    @Binding var station: HotelStation
    let voyage: WakeVoyage
    @State private var strategy = HotelStrategy.rooms
    @State private var days = 2

    var body: some View {
        let preview = HotelRehearsal.compare(strategy, station: station, voyage: voyage)
        HotelPage("Compare service plans", detail: "Each rehearsal uses the current ship assignments and the same calculation as the hotel watch.") {
            strategyCard(preview)
            differences(preview)
            projection(preview)
        }
    }

    private func strategyCard(_ preview: HotelRehearsal) -> some View {
        HotelBlock("Service plan") {
            HotelMenu("Rehearse", options: HotelStrategy.allCases, selection: $strategy)
            Text(strategy.description).font(.subheadline).foregroundStyle(WakeInk.muted)
            Button {
                station = preview.candidate
            } label: {
                Label("Use in this hotel draft", systemImage: "checkmark.circle.fill")
                    .font(.headline).frame(minHeight: 44)
            }.foregroundStyle(WakeInk.teal).disabled(station == preview.candidate)
            .accessibilityIdentifier("hotel.compare.apply")
        }
    }

    private func differences(_ preview: HotelRehearsal) -> some View {
        HotelBlock("Current → Proposed") {
            HotelReading("Hotel expense", value: "$\(preview.current.invoice) → $\(preview.proposed.invoice)")
            ForEach(preview.serviceChanges(), id: \.0) { value in HotelReading(value.0, value: "\(value.1) → \(value.2)") }
            ForEach(HotelVenue.allCases) { venue in
                let change = preview.changedBookings(for: venue)
                if change != 0 {
                    HotelReading(venue.rawValue + " confirmed", value: change.formatted(.number.sign(strategy: .always())))
                }
            }
        }
    }

    private func projection(_ preview: HotelRehearsal) -> some View {
        let maximum = min(3, max(1, voyage.days - voyage.day + 1))
        let count = min(maximum, days)
        let watches = preview.nextWatches(voyage, count: count)
        return HotelBlock("Hotel watch projection") {
            Stepper("Watches · \(count)", value: Binding(get: { count }, set: { days = $0 }), in: 1...maximum)
            Text("Ship crew assignments stay fixed. Tonight's tickets, clean linen and cabin queues carry into the next projection.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
            ForEach(watches) { report in
                Divider()
                HotelReading("Day \(report.day)", value: "$\(report.cost) · \(report.cabins) cabins")
            }
        }
    }
}
