import SwiftUI

struct GalleyPantryDesk: View {
    @Binding var station: GalleyStation
    let voyage: WakeVoyage
    @State private var zone: GalleyZone = .cold
    @State private var food: GalleyFood = .greens

    var body: some View {
        GalleySheet(title: "Pantry manifest") {
            zoneGauges()
            lotsSection()
            stockCard()
            expiryBoard()
        }
    }

    private func zoneGauges() -> some View {
        Section("Storage space") {
            ForEach(GalleyZone.allCases) { location in
                VStack(alignment: .leading) {
                    LabeledContent(location.rawValue, value: "\(station.pantry.occupied(location)) / \(location.capacity) units")
                    ProgressView(value: Double(station.pantry.occupied(location)), total: Double(location.capacity))
                        .tint(location == .frozen ? WakeInk.teal : WakeInk.orange)
                }
            }
        }
    }

    private func lotsSection() -> some View {
        let lots = station.pantry.inZone(zone)
        return Section("Stock lots") {
            Picker("Location", selection: $zone) { ForEach(GalleyZone.allCases) { Text($0.rawValue).tag($0) } }
            if lots.isEmpty { Text("No stock in this locker.").foregroundStyle(WakeInk.muted) }
            ForEach(lots) { lot in
                NavigationLink {
                    GalleyLotDesk(station: $station, day: voyage.day, id: lot.id)
                } label: { lotLabel(lot) }
            }
        }
    }

    private func lotLabel(_ lot: GalleyLot) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Lot \(lot.id) · \(lot.food.rawValue)").font(.headline)
            Text("\(lot.units) units · last use day \(lot.useBy) · received day \(lot.received)")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func stockCard() -> some View {
        let manifest = station.pantry.inventory(on: voyage.day)
        let next = station.pantry.nextToOpen(food, day: voyage.day)
        return Section("Ingredient card") {
            Picker("Ingredient", selection: $food) { ForEach(GalleyFood.allCases) { Text($0.rawValue).tag($0) } }
            LabeledContent("Available to issue", value: "\(manifest[food, default: 0]) units")
            LabeledContent("Required on today's menu", value: "\(station.requirementSheet(voyage)[food, default: 0]) units")
            LabeledContent("Gap after today's deliveries", value: "\(station.coverRequirement(food, voyage: voyage)) units")
            LabeledContent("Due by arrival day", value: "\(station.orders.inbound(food, through: voyage.days)) units")
            if let lot = next.first { LabeledContent("Open first", value: "Lot \(lot)") }
        }
    }

    private func expiryBoard() -> some View {
        let lots = station.pantry.expiryList(through: voyage.day + 1)
        return Section("Due this watch or next") {
            if lots.isEmpty { Text("No lots reach their use-by day in this window.").foregroundStyle(WakeInk.muted) }
            ForEach(lots) { lot in
                NavigationLink { GalleyLotDesk(station: $station, day: voyage.day, id: lot.id) } label: {
                    LabeledContent("Lot \(lot.id) · \(lot.food.rawValue)", value: lot.daysLeft(on: voyage.day) == 0 ? "Today" : "Next watch")
                }
            }
        }
    }
}

struct GalleyLotDesk: View {
    @Binding var station: GalleyStation
    let day: Int
    let id: Int
    @State private var quantity = 1
    @State private var confirmDiscard = false

    var body: some View {
        GalleySheet(title: "Lot \(id)") {
            if let lot = station.pantry.lots.first(where: { $0.id == id }) {
                lotSummary(lot)
                handling(lot)
            } else {
                Section { Text("This lot has been removed from the manifest.") }
            }
        }.confirmationDialog("Write off \(quantity) stock units?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Write off stock", role: .destructive) { station.writeOff(id, units: quantity); quantity = 1 }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func lotSummary(_ lot: GalleyLot) -> some View {
        Section(lot.food.rawValue) {
            LabeledContent("Locker", value: lot.zone.rawValue)
            LabeledContent("Received", value: "Day \(lot.received)")
            LabeledContent("Use by", value: "Day \(lot.useBy)")
            LabeledContent("Issue status", value: lot.available(on: day) ? "Ready for kitchen" : "Frozen reserve")
            LabeledContent("Quantity", value: "\(lot.units) units")
        }
    }

    private func handling(_ lot: GalleyLot) -> some View {
        let destination: GalleyZone = lot.zone == .frozen ? lot.food.home : .frozen
        let capacity = station.pantry.moveLimit(for: id, to: destination, day: day)
        return Section {
            Stepper("Units to handle · \(quantity)", value: $quantity, in: 1...max(1,lot.units))
            if lot.accepts(destination, on: day) {
                Button(destination == .frozen ? "Freeze selected units" : "Thaw selected units into chiller") {
                    _ = station.pantry.relocate(id, units: quantity, to: destination, day: day)
                    quantity = 1
                }.disabled(quantity > capacity)
                LabeledContent("Transfer capacity", value: "\(capacity) units")
            }
            Button("Write off selected units", role: .destructive) { confirmDiscard = true }
                .disabled(quantity > lot.units || quantity > 330 - station.discardedToday)
        } footer: {
            Text("Frozen lots are unavailable for cooking. Thawed lots return to the issue queue and cannot be frozen again.")
        }
    }
}

struct GalleyFreightDesk: View {
    @Binding var station: GalleyStation
    let voyage: WakeVoyage
    @State private var food: GalleyFood = .greens
    @State private var cases = 2
    @State private var carrier: GalleyCarrier = .tender
    @State private var receipt: String?

    var body: some View {
        GalleySheet(title: "Provision orders") {
            specifications()
            carrierBoard()
            quote()
            orderBook()
        }
    }

    private func specifications() -> some View {
        Section("Purchase requisition") {
            Picker("Cargo", selection: $food) { ForEach(GalleyFood.allCases) { Text($0.rawValue).tag($0) } }
            Stepper("Cases · \(cases) (\(cases * 6) units)", value: $cases, in: 1...4)
            LabeledContent("Empty space now", value: "\(station.pantry.remainingRoom(in: food.home)) units")
        }
    }

    private func carrierBoard() -> some View {
        let options = GalleyCarrier.offers(food: food, day: voyage.day, end: voyage.days)
        let comparison = station.orders.compareCarriers(food: food, cases: cases, day: voyage.day, end: voyage.days)
        return Section("Delivery quotes") {
            ForEach(options) { option in
                Button {
                    carrier = option; receipt = nil
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(option.rawValue).foregroundStyle(WakeInk.navy)
                            Text("Due day \(option.due(after: voyage.day)) · $\(option.quotation(for: food, cases: cases))")
                                .font(.footnote).foregroundStyle(WakeInk.muted)
                        }
                        Spacer()
                        if option == carrier { Image(systemName: "checkmark") }
                    }
                }
            }
            if let best = comparison.first { LabeledContent("Lowest feasible quote", value: best.rawValue) }
        }.onChange(of: food) { _, _ in
            if !options.contains(carrier) { carrier = options.first ?? .tender }
            receipt = nil
        }
    }

    private func quote() -> some View {
        let day = carrier.due(after: voyage.day)
        let issue = station.orders.bookingIssue(food: food, cases: cases, carrier: carrier, day: voyage.day, end: voyage.days)
        return Section {
            LabeledContent("Remaining day \(day) allowance", value: "$\(station.orders.reserveForDelivery(on: day))")
            Button("Book \(cases) cases · $\(carrier.quotation(for: food, cases: cases))") { placeOrder() }
                .disabled(issue != nil)
            if let issue { Text(issue).font(.footnote).foregroundStyle(WakeInk.orange) }
            if let receipt { Text(receipt).font(.footnote).foregroundStyle(WakeInk.teal) }
        } footer: { Text("Deliveries arrive before breakfast on the due day. Overflow is charged and recorded as stock waste.") }
    }

    private func placeOrder() {
        if station.orders.book(food: food, cases: cases, carrier: carrier, day: voyage.day, end: voyage.days) {
            receipt = "Booked \(cases * 6) units of \(food.rawValue.lowercased()) for day \(carrier.due(after: voyage.day))."
        }
    }

    private func orderBook() -> some View {
        Section("Outstanding freight") {
            if station.orders.orders.isEmpty { Text("No freight is booked.").foregroundStyle(WakeInk.muted) }
            ForEach(station.orders.orders.sorted { ($0.due, $0.id) < ($1.due, $1.id) }) { order in
                VStack(alignment: .leading, spacing: 4) {
                    Text("Day \(order.due) · \(order.food.rawValue)").font(.headline)
                    Text("\(order.units) units · \(order.carrier.rawValue) · $\(order.price)").font(.footnote)
                    if order.ordered == voyage.day {
                        Button("Cancel order \(order.id)") {
                            _ = station.orders.cancel(order.id, orderedToday: voyage.day)
                            receipt = "Order \(order.id) canceled."
                        }
                    } else { Text("Dispatched").font(.caption).foregroundStyle(WakeInk.muted) }
                }
            }
        }
    }
}
