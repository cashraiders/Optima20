import SwiftUI

struct HotelRequestsPage: View {
    @Binding var station: HotelStation
    let voyage: WakeVoyage
    @State private var dueOnly = false

    var body: some View {
        let sheet = station.watchSheet(voyage)
        HotelPage("Guest requests", detail: "Schedule deliveries and service recovery against the runners and clean kits available after breakfast.") {
            dispatchBoard(sheet)
            requestQueue(sheet)
        }
    }

    private func dispatchBoard(_ sheet: HotelWatchSheet) -> some View {
        HotelBlock("Runner dispatch") {
            HotelMenu("Queue order", options: HotelDeskOrder.allCases, selection: $station.desk.order)
            Toggle("Book a relief runner", isOn: Binding(
                get: { station.desk.extraRunner }, set: { _ = station.desk.reserveRunner($0, voyage: voyage) }
            )).tint(WakeInk.teal).disabled(!station.desk.extraRunner && !station.desk.allowedToExpedite(voyage))
            HotelMenu("Linen priority", options: HotelLinenPriority.allCases, selection: $station.linenPriority)
            HotelReading("Scheduled desk time", value: "\(sheet.desk.usedMinutes) / \(sheet.desk.availableMinutes) min")
            HotelReading("Past promise after service", value: "\(sheet.desk.overdue)")
            HotelReading("Dispatch charge", value: "$\(sheet.desk.expense)")
        }
    }

    private func requestQueue(_ sheet: HotelWatchSheet) -> some View {
        let tickets = station.desk.sortedTickets(on: voyage.day).filter { !dueOnly || $0.isDue(on: voyage.day) }
        return HotelBlock("Request slips") {
            Toggle("Due this watch", isOn: $dueOnly).tint(WakeInk.teal)
            if tickets.isEmpty {
                Text(dueOnly ? "No requests are due this watch." : "The request board is clear.")
                    .foregroundStyle(WakeInk.muted)
            }
            ForEach(tickets) { ticket in
                Divider()
                NavigationLink { HotelRequestCard(station: $station, voyage: voyage, id: ticket.id) } label: {
                    HotelRouteLabel(ticket.type.rawValue, symbol: ticket.flagged ? "flag.fill" : ticket.type.symbol,
                                    detail: "\(ticket.party.rawValue) · \(station.desk.heldReason(ticket, plan: sheet.desk, linen: station.deskLinen(sheet)))")
                }.accessibilityIdentifier("hotel.request.\(ticket.id)")
            }
        }
    }
}

private struct HotelRequestCard: View {
    @Binding var station: HotelStation
    let voyage: WakeVoyage
    let id: Int

    var body: some View {
        let sheet = station.watchSheet(voyage)
        if let ticket = station.desk.ticket(id) {
            HotelPage(ticket.type.rawValue, detail: ticket.reference() + " · " + ticket.party.rawValue) {
                remedySlip(ticket, sheet: sheet)
                prioritySlip(ticket)
            }
        } else {
            ContentUnavailableView("Request closed", systemImage: "checkmark.circle",
                                   description: Text("This request is no longer on the open board."))
        }
    }

    private func remedySlip(_ ticket: HotelTicket, sheet: HotelWatchSheet) -> some View {
        HotelBlock("Service response") {
            HotelMenu("Response", options: ticket.permittedRemedies(on: voyage.day), selection: Binding(
                get: { ticket.remedy }, set: { _ = station.desk.chooseRemedy($0, for: ticket.id, today: voyage.day) }
            ))
            HotelReading("Waiting", value: "\(ticket.daysWaiting(on: voyage.day)) days")
            HotelReading("Runner time", value: "\(ticket.workRequired()) min")
            HotelReading("Clean kits", value: "\(ticket.kitsRequested())")
            HotelReading("Expense if fulfilled", value: "$\(ticket.charge())")
            Text(station.desk.heldReason(ticket, plan: sheet.desk, linen: station.deskLinen(sheet)))
                .font(.subheadline.weight(.semibold)).foregroundStyle(WakeInk.teal)
        }
    }

    private func prioritySlip(_ ticket: HotelTicket) -> some View {
        HotelBlock("Priority handling") {
            Text("Two requests can be flagged ahead of the normal queue.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
            Button {
                _ = station.desk.markPriority(ticket.id)
            } label: {
                Label(ticket.flagged ? "Remove priority flag" : "Flag for priority handling",
                      systemImage: ticket.flagged ? "flag.slash" : "flag")
                    .frame(minHeight: 44)
            }.disabled(!ticket.flagged && station.desk.tickets.filter(\.flagged).count >= 2).foregroundStyle(WakeInk.orange)
        }
    }
}

struct HotelBreakfastPage: View {
    @Binding var station: HotelStation
    let voyage: WakeVoyage
    @State private var party = HotelParty.explorers

    var body: some View {
        let sheet = station.watchSheet(voyage)
        HotelPage("Breakfast rounds", detail: "Plan standing tray orders for each party. Breakfast and guest requests share runner time.") {
            orderCard()
            cartLoad(sheet.trays)
            routeManifest(sheet.trays)
        }
    }

    private func orderCard() -> some View {
        let item = station.breakfast.order(for: party)
        let demand = station.breakfast.interested(party, voyage: voyage, manifest: station.manifest)
        return HotelBlock("Standing order") {
            HotelMenu("Party", options: HotelParty.allCases, selection: $party)
            HotelReading("Current interest", value: "\(demand) trays")
            Stepper("Trays ordered · \(item.quantity)", value: Binding(
                get: { min(item.quantity, demand) }, set: { count in reviseOrder { $0.quantity = count } }
            ), in: 0...demand)
            .accessibilityIdentifier("hotel.trays.quantity")
            HotelMenu("Tray", options: HotelTray.allCases, selection: Binding(
                get: { item.style }, set: { style in reviseOrder { $0.style = style } }
            )).disabled(item.quantity == 0)
            HotelMenu("Delivery", options: HotelDelivery.allCases, selection: Binding(
                get: { item.delivery }, set: { delivery in reviseOrder { $0.delivery = delivery } }
            )).disabled(item.quantity == 0)
            Button {
                let recommendation = station.breakfast.suggested(party, voyage: voyage, manifest: station.manifest)
                _ = station.breakfast.write(recommendation, voyage: voyage, manifest: station.manifest)
            } label: { Label("Use the watch suggestion", systemImage: "sparkles").frame(minHeight: 44) }
            .foregroundStyle(WakeInk.teal)
        }
    }

    private func reviseOrder(_ update: (inout HotelTrayOrder) -> Void) {
        var item = station.breakfast.order(for: party)
        update(&item)
        _ = station.breakfast.write(item, voyage: voyage, manifest: station.manifest)
    }

    private func cartLoad(_ plan: HotelCartRun) -> some View {
        HotelBlock("Cart manifest") {
            HotelReading("Loaded spaces", value: "\(plan.usedSpace) / \(station.breakfast.loadSpace(voyage))")
            HotelReading("Delivery time", value: "\(plan.usedMinutes) / \(station.breakfast.runnerWindow(voyage)) min")
            HotelReading("Not delivered", value: "\(station.breakfast.missedOrders(plan)) trays")
            HotelReading("Tray service expense", value: "$\(plan.expense)")
        }
    }

    private func routeManifest(_ plan: HotelCartRun) -> some View {
        HotelBlock("Loading order") {
            ForEach(station.breakfast.loadingOrder(), id: \.self) { party in
                let item = station.breakfast.order(for: party)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(party.rawValue)
                        Text("\(plan.delivered[party] ?? 0) of \(item.quantity) delivered")
                            .font(.caption).foregroundStyle(WakeInk.muted)
                    }
                    Spacer()
                    if item.quantity > 0 && station.breakfast.standing.first?.party != party {
                        Button { _ = station.breakfast.advance(party) } label: {
                            Image(systemName: "arrow.up.circle").frame(width: 44, height: 44)
                        }.accessibilityLabel("Load \(party.rawValue) earlier").foregroundStyle(WakeInk.teal)
                    }
                }
            }
        }
    }
}
