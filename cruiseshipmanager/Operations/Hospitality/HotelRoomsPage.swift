import SwiftUI

struct HotelRoomsPage: View {
    @Binding var station: HotelStation
    let voyage: WakeVoyage
    @State private var party = HotelParty.families

    var body: some View {
        let sheet = station.watchSheet(voyage)
        HotelPage("Cabin manifest", detail: "Inspect each room class, move a party into a clean opening, and set today's servicing order.") {
            partyManifest()
            servicePlan(sheet)
            turnoverBoard(sheet.cabins)
        }
    }

    private func partyManifest() -> some View {
        HotelBlock("Guest rooming list") {
            HotelMenu("Party", options: HotelParty.allCases, selection: $party)
            HotelReading("Passengers", value: "\(station.manifest.passengers(in: party, voyage: voyage))")
            Text(party.interest).font(.footnote).foregroundStyle(WakeInk.muted)
            ForEach(HotelCabin.allCases) { grade in
                Divider()
                roomClass(grade)
            }
        }
    }

    private func roomClass(_ grade: HotelCabin) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HotelReading(grade.rawValue, value: "\(station.manifest.assigned(party, to: grade, voyage: voyage)) occupied")
            if let next = grade.nextGrade {
                Button {
                    _ = station.upgrade(party, from: grade, voyage: voyage)
                } label: {
                    Label("Upgrade one to " + next.rawValue.lowercased(), systemImage: "arrow.up.right.circle")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .foregroundStyle(WakeInk.teal)
                .disabled(!station.housekeeping.mayUpgrade(party, from: grade, manifest: station.manifest, voyage: voyage))
                .accessibilityIdentifier("hotel.upgrade." + grade.rawValue)
            }
        }
    }

    private func servicePlan(_ sheet: HotelWatchSheet) -> some View {
        HotelBlock("Housekeeping order") {
            HotelMenu("Service", options: HotelCleaning.allCases, selection: $station.housekeeping.service)
            HotelMenu("Floor priority", options: HotelDeckChoice.allCases, selection: $station.housekeeping.priority)
            HotelMenu("Linen priority", options: HotelLinenPriority.allCases, selection: $station.linenPriority)
            Stepper("Overtime · \(station.housekeeping.overtime) × 20 min", value: Binding(
                get: { station.housekeeping.overtime }, set: { _ = station.housekeeping.setOvertime($0, voyage: voyage) }
            ), in: 0...(voyage.allocation(for: .cabins).crew == 0 ? 0 : 2))
            .accessibilityIdentifier("hotel.overtime")
            HotelReading("Available crew time", value: "\(station.housekeeping.crewMinutes(voyage)) min")
            HotelReading("Scheduled service", value: "\(sheet.cabins.minutesUsed) min · \(sheet.cabins.kitsUsed) kits")
        }
    }

    private func turnoverBoard(_ plan: HotelCabinRun) -> some View {
        HotelBlock("Turnover queue") {
            ForEach(station.housekeeping.gradingOrder(), id: \.self) { grade in
                VStack(alignment: .leading, spacing: 3) {
                    HotelReading(grade.rawValue, value: "\(plan.finished[grade] ?? 0) of \(station.housekeeping.pending(grade)) serviced")
                    Text("\(station.manifest.occupied(grade, voyage: voyage))/\(station.manifest.berths(grade, voyage: voyage)) rooms occupied · \(station.housekeeping.remaining(after: plan, grade: grade)) waiting")
                        .font(.caption).foregroundStyle(WakeInk.muted)
                }
            }
        }
    }
}

struct HotelLinenPage: View {
    @Binding var station: HotelStation
    let voyage: WakeVoyage

    var body: some View {
        let sheet = station.watchSheet(voyage)
        HotelPage("Linen room", detail: "Wash and dry are separate stages. Kits washed today reach the drying room on the next watch.") {
            stockboard(sheet.linen)
            machines()
            issueForecast(sheet)
        }
    }

    private func stockboard(_ run: HotelLinenRun) -> some View {
        HotelBlock("Linen circulation") {
            HotelReading("Clean shelf", value: "\(station.laundry.shelf) kits")
            HotelReading("Soiled basket", value: "\(station.laundry.basket) kits")
            HotelReading("Awaiting drying", value: "\(station.laundry.damp) kits")
            Divider()
            HotelReading("Dry and ready this watch", value: "\(run.kitsOnShelf) kits")
        }
    }

    private func machines() -> some View {
        let limit = station.laundry.machineLimit(voyage)
        return HotelBlock("Machine orders") {
            HotelMenu("Wash", options: HotelWash.allCases, selection: $station.laundry.cycle)
            HotelMenu("Dry", options: HotelDry.allCases, selection: $station.laundry.drying)
            Stepper("Wash batches · \(station.laundry.batches)", value: Binding(
                get: { min(limit, station.laundry.batches) }, set: { _ = station.laundry.setBatches($0, voyage: voyage) }
            ), in: 0...limit)
            HotelReading("Wash capacity", value: "\(station.laundry.washCapacity(voyage)) kits")
            HotelReading("Drying capacity", value: "\(station.laundry.dryingCapacity(voyage)) kits")
            if voyage.day < voyage.days {
                let recommendation = station.laundry.suggestedBatches(neededTomorrow: station.tomorrowLinen(voyage), voyage: voyage)
                Button {
                    _ = station.laundry.setBatches(recommendation, voyage: voyage)
                } label: {
                    Label("Set \(recommendation) batches for tomorrow's cabin demand", systemImage: "calendar.badge.clock")
                        .font(.subheadline).frame(minHeight: 44)
                }.foregroundStyle(WakeInk.teal).disabled(station.laundry.batches == recommendation)
            }
        }
    }

    private func issueForecast(_ sheet: HotelWatchSheet) -> some View {
        let issued = sheet.cabins.kitsUsed + sheet.desk.kits
        let target = station.housekeeping.queue.values.reduce(0, +) * station.housekeeping.service.linenKits
        return HotelBlock("End of watch") {
            HotelReading("Washed / dried", value: "\(sheet.linen.washed) / \(sheet.linen.dried)")
            HotelReading("Issued to cabins / guests", value: "\(sheet.cabins.kitsUsed) / \(sheet.desk.kits)")
            HotelReading("Remaining clean", value: "\(sheet.linen.kitsOnShelf - issued) kits")
            HotelReading("Next soiled basket", value: "\(station.laundry.nextBasket(issued: issued, voyage: voyage)) kits")
            HotelReading("Short of full cabin demand", value: "\(station.laundry.shortfall(for: target, voyage: voyage)) kits")
            HotelReading("Laundry charge", value: "$\(sheet.linen.expense)")
        }
    }
}
