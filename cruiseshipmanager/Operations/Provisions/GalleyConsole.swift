import SwiftUI

struct GalleyConsole: View {
    @Binding var station: GalleyStation
    let voyage: WakeVoyage

    var body: some View {
        let run = station.preview(voyage)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                overview(run)
                if let meal = run.hardestService() { watchBrief(meal) }
                routes()
            }.padding(WakeInk.margin).frame(maxWidth: 650).frame(maxWidth: .infinity)
        }.background(WakeInk.paper)
    }

    private func overview(_ run: GalleyWatchRun) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("GALLEY  /  DAY \(voyage.day)", systemImage: "fork.knife")
                .font(WakeInk.instrument).foregroundStyle(WakeInk.orange)
            Text("Service board").font(WakeInk.deckTitle)
            Text("\(run.receipt.served) of \(run.receipt.demand) covers").font(.title2.bold().monospacedDigit())
            ProgressView(value: Double(run.receipt.fulfillment()), total: 100).tint(WakeInk.teal)
            Text("Covers follow the hotel manifest. Cabin breakfast deliveries reduce dining-room demand, and fewer guests attend lunch on port days.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }.frame(maxWidth: .infinity, alignment: .leading).padding().background(WakeInk.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private func watchBrief(_ ticket: GalleyMealTicket) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "tray.2").foregroundStyle(WakeInk.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(ticket.meal.rawValue + " brief").font(.headline)
                Text("\(ticket.served)/\(ticket.demand) covers · \(station.hall.weightedWait(in: ticket.waves)) min average table wait")
                    .font(.subheadline).foregroundStyle(WakeInk.muted)
            }
        }
    }

    private func routes() -> some View {
        VStack(spacing: 0) {
            deskLink("Menu & recipes", "Select mains, alternatives and batch sizes", "menucard") { GalleyMenuDesk(station: $station, voyage: voyage) }
            deskLink("Menu rehearsal", "Compare service coverage, plant requests and waste", "rectangle.2.swap") { GalleyRotationLab(station: $station, voyage: voyage) }
            deskLink("Dining room", "Plan arrivals, tables and turn times", "table.furniture") { GalleySeatingDesk(station: $station, voyage: voyage) }
            deskLink("Production line", "Assign hands and inspect equipment limits", "stove") { GalleyCookDesk(station: $station, voyage: voyage) }
            deskLink("Pantry manifest", "Inspect lots, move stock and track expiry", "shippingbox") { GalleyPantryDesk(station: $station, voyage: voyage) }
            deskLink("Provision orders", "Compare carriers and book deliveries", "ferry") { GalleyFreightDesk(station: $station, voyage: voyage) }
            deskLink("Supply outlook", "Find shortages before the next port", "chart.xyaxis.line") { GalleyForecastDesk(station: $station, voyage: voyage) }
            deskLink("Quality & waste", "Adjust the pass and review service receipts", "checklist") { GalleyAuditDesk(station: $station, voyage: voyage) }
        }.background(WakeInk.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private func deskLink<Destination: View>(_ title: String, _ detail: String, _ symbol: String,
                                             @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink(destination: destination()) {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 26).foregroundStyle(WakeInk.teal)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(WakeInk.navy)
                    Text(detail).font(.footnote).foregroundStyle(WakeInk.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(WakeInk.muted)
            }.padding(.horizontal, 15).padding(.vertical, 12).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct GalleySheet<BodyContent: View>: View {
    let title: String
    @ViewBuilder let content: () -> BodyContent
    var body: some View {
        Form { content() }
            .scrollContentBackground(.hidden).background(WakeInk.paper)
            .foregroundStyle(WakeInk.navy).tint(WakeInk.orange)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

struct GalleyMealSelector: View {
    @Binding var meal: GalleyMeal
    var body: some View {
        Picker("Meal", selection: $meal) {
            ForEach(GalleyMeal.allCases) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented)
    }
}
