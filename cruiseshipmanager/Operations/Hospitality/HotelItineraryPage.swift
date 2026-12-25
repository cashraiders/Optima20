import SwiftUI

struct HotelItineraryPage: View {
    @Binding var station: HotelStation
    let voyage: WakeVoyage
    @State private var party = HotelParty.families
    @State private var venue = HotelVenue.theater

    var body: some View {
        let itinerary = HotelItinerary(station: station, voyage: voyage, party: party)
        let audience = station.watchSheet(voyage).audience
        HotelPage("Guest itineraries", detail: "Guests can attend one activity at a time. Compare an alternate time before rescheduling a whole venue.") {
            HotelBlock("Passenger group") {
                HotelMenu("Party", options: HotelParty.allCases, selection: $party)
                HotelReading("Passengers aboard", value: "\(station.manifest.passengers(in: party, voyage: voyage))")
            }
            ForEach(HotelSlot.allCases) { slot in scheduleBlock(slot, itinerary: itinerary, audience: audience) }
            timeComparison(itinerary)
        }
    }

    private func scheduleBlock(_ slot: HotelSlot, itinerary: HotelItinerary, audience: HotelAudience) -> some View {
        HotelBlock(slot.rawValue) {
            ForEach(itinerary.activities(in: slot)) { venue in
                VStack(alignment: .leading, spacing: 4) {
                    Label(station.programs.card(venue).activity.rawValue, systemImage: venue.symbol).font(.subheadline)
                    Text(itinerary.ticketSummary(venue, plan: audience)).font(.caption).foregroundStyle(WakeInk.muted)
                }
            }
            HotelReading("Guests without a program", value: "\(itinerary.freePassengers(in: slot, plan: audience))")
            let waiting = itinerary.unsettled(in: slot, plan: audience)
            if waiting > 0 { HotelReading("Unconfirmed reservations", value: "\(waiting)") }
        }
    }

    private func timeComparison(_ itinerary: HotelItinerary) -> some View {
        let options = itinerary.alternatives(for: venue)
        let current = station.programs.card(venue)
        let best = itinerary.leastDisruptive(options, current: current.slot)
        return HotelBlock("Compare session times") {
            HotelMenu("Venue", options: HotelVenue.allCases, selection: $venue)
            Text("Booking totals include all venues. The suggested time protects confirmed seats first.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
            ForEach(options) { option in
                Divider()
                alternativeRow(option, recommended: best?.slot == option.slot, current: current)
            }
        }
    }

    private func alternativeRow(_ option: HotelSessionOption, recommended: Bool, current: HotelVenueCard) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(option.slot.rawValue).font(.subheadline.weight(.semibold))
                if recommended { Image(systemName: "checkmark.seal").foregroundStyle(WakeInk.teal).accessibilityLabel("Suggested time") }
                Spacer()
                Button(option.slot == current.slot ? "Scheduled" : "Move here") {
                    station.programs.schedule(current.activity, in: option.slot)
                }.disabled(option.slot == current.slot || !current.open).frame(minHeight: 44).foregroundStyle(WakeInk.teal)
            }
            Text("\(option.cohortConfirmed) for this party · \(option.confirmedAboard) booked shipwide · \(option.expectedAudience) at the session")
                .font(.caption).foregroundStyle(WakeInk.muted)
        }
    }
}
