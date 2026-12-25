import SwiftUI

struct HotelVenuePage: View {
    @Binding var station: HotelStation
    let voyage: WakeVoyage
    let venue: HotelVenue
    @State private var party = HotelParty.families

    var body: some View {
        let card = station.programs.card(venue)
        let audience = station.watchSheet(voyage).audience
        HotelPage(venue.rawValue, detail: "Set the program, schedule the session, and allocate blocks before walk-in guests are admitted.") {
            callSheet(card)
            bookingSlip(card, audience: audience)
            guestList(audience)
            crowdReport(card, audience: audience)
        }
    }

    private func callSheet(_ card: HotelVenueCard) -> some View {
        HotelBlock("Program call sheet") {
            Toggle("Open this watch", isOn: Binding(
                get: { card.open }, set: { station.programs.setOpen($0, for: venue) }
            )).tint(WakeInk.teal)
            HotelMenu("Activity", options: venue.playbill(), selection: Binding(
                get: { card.activity }, set: { station.programs.schedule($0, in: card.slot) }
            ))
            HotelMenu("Time", options: HotelSlot.allCases, selection: Binding(
                get: { card.slot }, set: { station.programs.schedule(card.activity, in: $0) }
            ))
            HotelReading("Hosts required", value: "\(card.activity.hostsNeeded)")
            HotelReading("Assigned department", value: "\(voyage.allocation(for: venue.department).crew) crew")
            Toggle("Send the relief host here", isOn: Binding(
                get: { station.programs.extraHost == venue },
                set: { _ = station.programs.assignHost(to: $0 ? venue : nil, voyage: voyage) }
            ))
            .tint(WakeInk.teal).disabled(station.programs.extraHost != venue && (!card.open || voyage.allocation(for: .crew).crew < 2))
            if let message = station.programs.conflictNote(venue) {
                Text(message).font(.footnote).foregroundStyle(WakeInk.muted)
            }
        }
    }

    private func bookingSlip(_ card: HotelVenueCard, audience: HotelAudience) -> some View {
        let count = station.programs.requested(party, at: venue)
        let maximum = station.manifest.passengers(in: party, voyage: voyage)
        return HotelBlock("Booking slip") {
            HotelMenu("Admission", options: HotelAdmission.allCases, selection: Binding(
                get: { card.admission }, set: { station.programs.setAdmission($0, for: venue) }
            ))
            HotelMenu("Party", options: HotelParty.allCases, selection: $party)
            Stepper("Requested seats · \(count)", value: Binding(
                get: { count },
                set: { _ = station.programs.book($0, for: party, at: venue, manifest: station.manifest, voyage: voyage) }
            ), in: 0...(card.open ? maximum : count))
            .accessibilityIdentifier("hotel.seats")
            HotelReading("Confirmed", value: "\(audience.reservedSeats(venue, party: party)) of \(count)")
            HStack {
                Button("Release seats") {
                    _ = station.programs.book(0, for: party, at: venue, manifest: station.manifest, voyage: voyage)
                }.disabled(count == 0)
                Spacer()
                Button("First in queue") { _ = station.programs.givePrecedence(party, at: venue) }
                    .disabled(count == 0 || station.programs.bookings.first?.id == HotelSeatRequest(party: party, venue: venue, seats: count).id)
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(WakeInk.teal).frame(minHeight: 44)
        }
    }

    private func guestList(_ audience: HotelAudience) -> some View {
        HotelBlock("Expected attendance") {
            ForEach(HotelParty.allCases) { group in
                VStack(alignment: .leading, spacing: 3) {
                    HotelReading(group.rawValue, value: "\(audience.audience(venue, party: group)) guests")
                    Text("\(audience.reservedSeats(venue, party: group)) booked · \(audience.arrivals(venue, party: group)) walk-in")
                        .font(.caption).foregroundStyle(WakeInk.muted)
                }
            }
        }
    }

    private func crowdReport(_ card: HotelVenueCard, audience: HotelAudience) -> some View {
        let relief = station.programs.hasRelief(venue, voyage: voyage)
        let cap = card.capacity(voyage, extraHost: relief)
        return HotelBlock("Capacity check") {
            HotelReading("Expected interest", value: "\(station.programs.expectedCrowd(venue, manifest: station.manifest, voyage: voyage))")
            HotelReading("Booking capacity", value: "\(card.bookableSeats(voyage, extraHost: relief))")
            HotelReading("Total seats", value: "\(cap)")
            HotelReading("Waiting for confirmation", value: "\(station.programs.waiting(venue, audience: audience))")
            HotelReading("Utilization", value: "\(station.programs.utilization(venue, audience: audience, voyage: voyage))%")
            if card.open && cap == 0 {
                Text("This session needs more hosts. Change the activity or send the relief host.")
                    .font(.footnote).foregroundStyle(WakeInk.orange)
            }
        }
    }
}
