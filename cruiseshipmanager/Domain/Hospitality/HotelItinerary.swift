import Foundation

struct HotelSessionOption: Equatable, Identifiable {
    let slot: HotelSlot
    let cohortConfirmed: Int
    let confirmedAboard: Int
    let expectedAudience: Int
    let competingReservations: Int
    var id: HotelSlot { slot }
}

struct HotelItinerary {
    let station: HotelStation
    let voyage: WakeVoyage
    let party: HotelParty

    func activities(in slot: HotelSlot) -> [HotelVenue] {
        HotelVenue.allCases.filter { station.programs.card($0).open && station.programs.card($0).slot == slot }
    }

    func unsettled(in slot: HotelSlot, plan: HotelAudience) -> Int {
        activities(in: slot).reduce(0) { count, venue in
            count + station.programs.requested(party, at: venue) - plan.reservedSeats(venue, party: party)
        }
    }

    func freePassengers(in slot: HotelSlot, plan: HotelAudience) -> Int {
        let aboard = station.manifest.passengers(in: party, voyage: voyage)
        return aboard - plan.busyGuests(party, in: slot, programs: station.programs)
    }

    func alternatives(for venue: HotelVenue) -> [HotelSessionOption] {
        HotelSlot.allCases.map { slot in
            var proposed = station.programs
            proposed.schedule(proposed.card(venue).activity, in: slot)
            let confirmed = proposed.confirmed(voyage, manifest: station.manifest)
            let crowd = proposed.admitWalkIns(voyage, manifest: station.manifest, confirmed: confirmed)
            let competition = HotelVenue.allCases.filter { $0 != venue && proposed.card($0).open && proposed.card($0).slot == slot }
            return HotelSessionOption(slot: slot, cohortConfirmed: confirmed.reservedSeats(venue, party: party),
                                      confirmedAboard: HotelVenue.allCases.reduce(0) { $0 + confirmed.reservedSeats($1) },
                                      expectedAudience: crowd.audience(venue),
                                      competingReservations: competition.reduce(0) { $0 + proposed.requested(party, at: $1) })
        }
    }

    func leastDisruptive(_ options: [HotelSessionOption], current: HotelSlot) -> HotelSessionOption? {
        options.sorted { left, right in
            if left.confirmedAboard != right.confirmedAboard { return left.confirmedAboard > right.confirmedAboard }
            if left.cohortConfirmed != right.cohortConfirmed { return left.cohortConfirmed > right.cohortConfirmed }
            if left.competingReservations != right.competingReservations { return left.competingReservations < right.competingReservations }
            if left.expectedAudience != right.expectedAudience { return left.expectedAudience > right.expectedAudience }
            if left.slot == current || right.slot == current { return left.slot == current && right.slot != current }
            return (HotelSlot.allCases.firstIndex(of: left.slot) ?? 0) < (HotelSlot.allCases.firstIndex(of: right.slot) ?? 0)
        }.first
    }

    func ticketSummary(_ venue: HotelVenue, plan: HotelAudience) -> String {
        let seats = station.programs.requested(party, at: venue)
        let confirmed = plan.reservedSeats(venue, party: party)
        let walkIns = plan.arrivals(venue, party: party)
        return "\(confirmed)/\(seats) booked · \(walkIns) expected walk-ins"
    }
}
