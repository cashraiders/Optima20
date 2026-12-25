import Foundation

enum HotelStrategy: String, CaseIterable, Identifiable {
    case rooms = "Cabin turnaround", family = "Family day", port = "Early port call"
    var id: Self { self }

    var description: String {
        switch self {
        case .rooms: "Prioritize the longest cabin queue, dry on racks and drums, and add housekeeping time."
        case .family: "Book family breakfast collection, schedule pool games and share the booking list."
        case .port: "Stage port picnics, program the morning briefing and prioritize requests due this watch."
        }
    }

    func apply(to station: inout HotelStation, voyage: WakeVoyage) {
        switch self {
        case .rooms:
            station.linenPriority = .rooms
            station.housekeeping.service = .standard
            station.housekeeping.priority = .pressure
            _ = station.housekeeping.setOvertime(2, voyage: voyage)
            station.laundry.drying = .combined
            _ = station.laundry.setBatches(station.laundry.machineLimit(voyage), voyage: voyage)
        case .family:
            station.programs.setOpen(true, for: .pool)
            station.programs.schedule(.games, in: .afternoon)
            station.programs.setAdmission(.balanced, for: .pool)
            _ = station.programs.assignHost(to: .pool, voyage: voyage)
            let seats = min(6, station.manifest.passengers(in: .families, voyage: voyage))
            _ = station.programs.book(seats, for: .families, at: .pool, manifest: station.manifest, voyage: voyage)
            var order = station.breakfast.suggested(.families, voyage: voyage, manifest: station.manifest)
            order.delivery = .lounge
            _ = station.breakfast.write(order, voyage: voyage, manifest: station.manifest)
        case .port:
            station.desk.order = .due
            _ = station.desk.reserveRunner(true, voyage: voyage)
            station.programs.setOpen(true, for: .salon)
            station.programs.schedule(.portTalk, in: .morning)
            let qty = min(4, station.breakfast.interested(.explorers, voyage: voyage, manifest: station.manifest))
            let order = HotelTrayOrder(party: .explorers, style: .picnic, delivery: .lounge, quantity: qty)
            _ = station.breakfast.write(order, voyage: voyage, manifest: station.manifest)
            station.linenPriority = .guests
        }
    }
}

struct HotelRehearsal {
    let candidate: HotelStation
    let current: HotelWatchSheet
    let proposed: HotelWatchSheet

    static func compare(_ strategy: HotelStrategy, station: HotelStation, voyage: WakeVoyage) -> Self {
        var changed = station
        strategy.apply(to: &changed, voyage: voyage)
        return Self(candidate: changed, current: station.watchSheet(voyage), proposed: changed.watchSheet(voyage))
    }

    func serviceChanges() -> [(String, Int, Int)] {
        [("Serviced cabins", current.cabins.roomsServiced, proposed.cabins.roomsServiced),
         ("Delivered trays", current.trays.total, proposed.trays.total),
         ("Requests completed", current.desk.sent.count, proposed.desk.sent.count),
         ("Requests past promise", current.desk.overdue, proposed.desk.overdue),
         ("Guest review", current.meanRating, proposed.meanRating)]
    }

    func changedBookings(for venue: HotelVenue) -> Int {
        proposed.audience.reservedSeats(venue) - current.audience.reservedSeats(venue)
    }

    /// This local projection honors the allocation calendar and never runs the ship's other stations.
    func nextWatches(_ voyage: WakeVoyage, count: Int) -> [HotelGuestReview] {
        var model = candidate
        var context = voyage
        var samples: [HotelGuestReview] = []
        let steps = min(3, max(0, count), voyage.days - voyage.day + 1)
        for _ in 0..<steps {
            model.close(context)
            if let report = model.reviews.last, report.day == context.day { samples.append(report) }
            context.openNextWatch()
        }
        return samples
    }
}
