import SwiftUI

struct HotelConsole: View {
    @Binding var station: HotelStation
    let voyage: WakeVoyage

    var body: some View {
        let sheet = station.watchSheet(voyage)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                watchBoard(sheet)
                roomServiceLinks(sheet)
                programLinks(sheet)
                reviewLink(sheet)
            }
            .padding(WakeInk.margin)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .background(WakeInk.paper)
        .accessibilityIdentifier("hotel.console")
    }

    private func watchBoard(_ sheet: HotelWatchSheet) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Label("HOTEL WATCH   /   DAY \(voyage.day)", systemImage: "bell")
                .font(WakeInk.instrument).foregroundStyle(WakeInk.teal)
            Text("Guest services").font(WakeInk.deckTitle)
            Text("\(station.manifest.totalGuests(voyage)) passengers aboard · \(voyage.route.origin) → \(voyage.route.destination)")
                .foregroundStyle(WakeInk.muted)
            Divider()
            HotelReading("Hotel expense", value: "$\(sheet.invoice)")
            HotelReading("Projected guest review", value: "\(sheet.meanRating) / 100")
        }
        .padding(17).frame(maxWidth: .infinity, alignment: .leading)
        .background(WakeInk.tint, in: RoundedRectangle(cornerRadius: WakeInk.corner))
        .foregroundStyle(WakeInk.navy)
    }

    private func roomServiceLinks(_ sheet: HotelWatchSheet) -> some View {
        HotelBlock("Cabin operations") {
            NavigationLink { HotelRoomsPage(station: $station, voyage: voyage) } label: {
                HotelRouteLabel("Cabin manifest", symbol: "bed.double", detail: "\(sheet.cabins.roomsServiced) cabins scheduled for service")
            }.accessibilityIdentifier("hotel.rooms")
            Divider()
            NavigationLink { HotelLinenPage(station: $station, voyage: voyage) } label: {
                HotelRouteLabel("Linen room", symbol: "washer", detail: "\(station.laundry.shelf) clean kits · \(station.laundry.damp) awaiting drying")
            }.accessibilityIdentifier("hotel.laundry")
            Divider()
            NavigationLink { HotelRequestsPage(station: $station, voyage: voyage) } label: {
                HotelRouteLabel("Guest requests", symbol: "bell.badge", detail: "\(sheet.desk.sent.count) of \(station.desk.tickets.count) scheduled")
            }.accessibilityIdentifier("hotel.requests")
            Divider()
            NavigationLink { HotelBreakfastPage(station: $station, voyage: voyage) } label: {
                HotelRouteLabel("Breakfast rounds", symbol: "cup.and.saucer", detail: "\(sheet.trays.total) trays on the cart")
            }.accessibilityIdentifier("hotel.breakfast")
        }
    }

    private func programLinks(_ sheet: HotelWatchSheet) -> some View {
        HotelBlock("Guest programs") {
            NavigationLink { HotelItineraryPage(station: $station, voyage: voyage) } label: {
                HotelRouteLabel("Guest itineraries", symbol: "calendar.day.timeline.left",
                                detail: "Compare competing activities and move a session")
            }.accessibilityIdentifier("hotel.itineraries")
            Divider()
            ForEach(HotelVenue.allCases) { venue in
                NavigationLink { HotelVenuePage(station: $station, voyage: voyage, venue: venue) } label: {
                    HotelRouteLabel(venue.rawValue, symbol: venue.symbol,
                                    detail: "\(station.programs.card(venue).activity.rawValue) · \(sheet.audience.audience(venue)) expected")
                }
                .accessibilityIdentifier("hotel.venue." + venue.rawValue)
                if venue != .salon { Divider() }
            }
        }
    }

    private func reviewLink(_ sheet: HotelWatchSheet) -> some View {
        HotelBlock("Watch report") {
            NavigationLink { HotelReviewPage(station: $station, voyage: voyage) } label: {
                HotelRouteLabel("Guest reviews & charges", symbol: "list.bullet.clipboard", detail:
                                station.lowestCohort(in: sheet).map { "Lowest projected rating · " + $0.rawValue } ?? "Current watch")
            }.accessibilityIdentifier("hotel.reviews")
        }
    }
}

struct HotelPage<Content: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, detail: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                Text(detail).font(.subheadline).foregroundStyle(WakeInk.muted)
                    .fixedSize(horizontal: false, vertical: true)
                content()
            }
            .padding(WakeInk.margin).frame(maxWidth: 680).frame(maxWidth: .infinity)
        }
        .background(WakeInk.paper)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .foregroundStyle(WakeInk.navy)
    }
}

struct HotelBlock<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline.weight(.semibold))
            VStack(alignment: .leading, spacing: 10) { content() }
                .buttonStyle(.plain)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WakeInk.surface, in: RoundedRectangle(cornerRadius: WakeInk.corner))
        .overlay { RoundedRectangle(cornerRadius: WakeInk.corner).strokeBorder(WakeInk.line).allowsHitTesting(false) }
        .foregroundStyle(WakeInk.navy)
    }
}

struct HotelReading: View {
    let title: String
    let value: String
    init(_ title: String, value: String) { self.title = title; self.value = value }
    var body: some View {
        LabeledContent {
            Text(value).fontWeight(.semibold).foregroundStyle(WakeInk.navy)
        } label: { Text(title).foregroundStyle(WakeInk.muted) }
        .font(.subheadline)
    }
}

struct HotelRouteLabel: View {
    let title: String
    let symbol: String
    let detail: String
    init(_ title: String, symbol: String, detail: String) { self.title = title; self.symbol = symbol; self.detail = detail }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 28).foregroundStyle(WakeInk.teal)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(WakeInk.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(WakeInk.muted)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct HotelMenu<Option: Hashable & RawRepresentable>: View where Option.RawValue == String {
    let title: String
    let options: [Option]
    @Binding var selection: Option

    init(_ title: String, options: [Option], selection: Binding<Option>) {
        self.title = title; self.options = options; _selection = selection
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title).fixedSize()
                Spacer()
                choices.fixedSize()
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(title).foregroundStyle(WakeInk.muted).font(.footnote)
                choices
            }
        }
    }

    private var choices: some View {
        Picker(title, selection: $selection) {
            ForEach(options, id: \.self) { Text($0.rawValue).tag($0) }
        }.labelsHidden().pickerStyle(.menu).frame(minHeight: 44).tint(WakeInk.teal)
    }
}
