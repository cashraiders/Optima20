import SwiftUI

struct FreightConsole: View {
    @Binding var station: FreightStation
    let voyage: WakeVoyage

    var body: some View {
        let receipt = station.report(voyage)
        TradePanel {
            dashboard(receipt)
            planning()
            intelligence()
        }
    }

    private func dashboard(_ row: FreightReceipt) -> some View {
        Section {
            Text("PORT TRANSFER  /  DAY \(row.day)").font(WakeInk.instrument).foregroundStyle(WakeInk.orange)
            Text("\(row.occupancy) / 16 pallets").font(WakeInk.deckTitle)
            ProgressView(value: Double(row.occupancy), total: 16)
            Text("\(row.count(.boarded)) loaded · \(row.count(.discharge)) on time · \(row.standing)/100 standing")
            if let message = row.bottleneck() ?? TradeCall(voyage).restrictions() {
                Text(message).font(.footnote).foregroundStyle(WakeInk.muted)
            }
        } footer: {
            Text("Ship fee $20 minus half the freight result, limited to $0–180. Deliver island mail on time for guest goodwill. Noisy lifts and late relays lose goodwill.")
        }
    }

    private func planning() -> some View {
        Section("Orders") {
            if FreightExchange(voyage).sailing(onOrAfter: voyage.day) != nil {
                NavigationLink { FreightBids(station: $station, voyage: voyage) } label: {
                    Label("Contract exchange", systemImage: "doc.text")
                }.accessibilityIdentifier("trade.bids")
            }
            NavigationLink { FreightLayout(station: $station, voyage: voyage) } label: {
                Label("Hold & care", systemImage: "square.stack.3d.up")
            }.accessibilityIdentifier("trade.hold")
            NavigationLink { FreightSchedule(station: $station, voyage: voyage) } label: {
                Label("Crane schedule", systemImage: "calendar.badge.clock")
            }.accessibilityIdentifier("trade.schedule")
        }
    }

    private func intelligence() -> some View {
        Section("Analysis") {
            NavigationLink("Port lanes") { FreightPorts(station: station, voyage: voyage) }.accessibilityIdentifier("trade.lanes")
            NavigationLink("Transfer outlook") { FreightOutlook(station: $station, voyage: voyage) }.accessibilityIdentifier("trade.transfers")
            NavigationLink("Today’s manifest") { FreightSheet(row: station.report(voyage), voyage: voyage) }.accessibilityIdentifier("trade.manifest")
            if !station.log.isEmpty {
                NavigationLink("Freight history") {
                    FreightHistory(report: FreightResults(rows: station.log), voyage: voyage)
                }
            }
        }
    }
}

private struct FreightBids: View {
    @Binding var station: FreightStation
    let voyage: WakeVoyage
    @State private var goal = FreightTarget.value
    @State private var notice = ""

    var body: some View {
        TradePanel {
            if let tender = station.firstPickup(voyage) {
                decision(tender)
                settings()
                queue(tender)
                Section("Offers") {
                    ForEach(tender.offers) { offer in terms(offer, tender: tender) }
                }
            } else {
                Text("Only final deliveries remain.")
            }
        }.navigationTitle("Contract exchange")
    }

    private func decision(_ tender: FreightTender) -> some View {
        let day = tender.terminal.shift.day
        return Section {
            Text("\(TradeCall.place(day, on: voyage)) · Day \(day)").font(WakeInk.headline)
            Text("\(tender.terminal.remaining) lift minutes after deliveries · \(tender.terminal.standing)/100 standing")
            Picker("Bid priority", selection: $goal) {
                ForEach(FreightTarget.allCases, id: \.self) { Text($0.rawValue) }
            }.onChange(of: goal) { notice = "" }
            Button("Optimize bids") { optimize(tender) }.accessibilityIdentifier("freight.select")
            if !notice.isEmpty {
                Text(notice).font(.footnote).foregroundStyle(WakeInk.teal)
                    .accessibilityIdentifier("freight.solution")
            }
        } footer: {
            Text("Tries feasible contracts and bay assignments, loading distant destinations first. Uses pickup weather through delivery. Assumes an on-time pier transfer and excludes fixed crew costs.")
        }
    }

    private func optimize(_ tender: FreightTender) {
        let choice = tender.solve(goal)
        let already = choice.match(station.plan)
        if !choice.picks.isEmpty { station.plan.commit(choice) }
        notice = (already ? "Already selected. " : "") + choice.summary()
    }

    private func settings() -> some View {
        Section {
            Picker("Booking policy", selection: Binding(get: { station.plan.policy },
                                                        set: { station.plan.mode($0); notice = "" })) {
                ForEach(FreightPolicy.allCases, id: \.self) { Text($0.rawValue) }
            }
            Stepper("Reserved slots · \(station.plan.reserve)", value: $station.plan.reserve, in: 0...5)
                .onChange(of: station.plan.reserve) { notice = "" }
        } footer: {
            Text("Manual bids apply to this pickup only. Automatic policies run at every port and replace all manual bids.")
        }
    }

    private func queue(_ tender: FreightTender) -> some View {
        let moves = tender.queue()
        return Section("Loading order") {
            if moves.isEmpty { Text("Select a contract below or optimize your bids.") }
            if station.plan.policy != .custom && moves.contains(where: { $0.action == .boarded }) {
                Button("Keep accepted bids as manual") { station.plan.lockAccepted(moves); notice = "" }
            }
            ForEach(moves) { move in
                VStack(alignment: .leading) {
                    Text("\(move.contract.kind.rawValue) · \(move.action.rawValue)").font(.headline)
                    Text(move.ticket()).font(.footnote).foregroundStyle(WakeInk.muted)
                    if station.plan.policy == .custom { revise(move) }
                }
            }
        }
    }

    private func revise(_ move: FreightMove) -> some View {
        HStack {
            Button("Load first") { station.plan.prioritize(move.id); notice = "" }
                .disabled(station.plan.picks.first?.id == move.id)
            Spacer()
            Button("Withdraw", role: .destructive) { station.plan.withdraw(move.id); notice = "" }
        }.buttonStyle(.borderless).frame(minHeight: 44)
    }

    private func terms(_ offer: FreightContract, tender: FreightTender) -> some View {
        DisclosureGroup {
            Text(offer.route(voyage))
            Text(offer.kind.standards()).font(.footnote)
            Text(tender.advice(offer)).foregroundStyle(WakeInk.teal)
            LabeledContent("Load", value: "\(offer.weight) t · \(offer.pallets) pallets")
            LabeledContent("Required standing", value: "\(offer.badge)")
            ForEach(FreightBay.allCases) { bay in place(offer, bay: bay, tender: tender) }
        } label: {
            LabeledContent(offer.kind.rawValue, value: "$\(offer.reward(arriving: offer.due))")
        }
    }

    private func place(_ offer: FreightContract, bay: FreightBay, tender: FreightTender) -> some View {
        let refusal = tender.terminal.rejection(offer, bay: bay)
        let margin = tender.quote(offer, bay: bay, on: tender.terminal.hold)
        return Button {
            station.plan.book(offer, bay: bay)
            notice = "Manual bid added. Check the loading order for conflicts."
        } label: {
            LabeledContent(bay.rawValue, value: refusal ?? "Bid · $\(margin) margin")
        }.disabled(refusal != nil)
    }
}

private struct FreightLayout: View {
    @Binding var station: FreightStation
    let voyage: WakeVoyage
    @State private var after = false

    var body: some View {
        let closed = station.loading(.init(TradeCall(voyage)), exchange: FreightExchange(voyage)).hold
        let hold = after ? closed : station.hold
        TradePanel {
            status(hold)
            protection()
            ForEach(FreightBay.allCases) { bay in compartment(bay, hold: hold) }
        }.navigationTitle("Hold & care")
    }

    private func status(_ hold: FreightHold) -> some View {
        Section {
            Picker("Moment", selection: $after) {
                Text("Opening").tag(false)
                Text("After lifts").tag(true)
            }.pickerStyle(.segmented)
            Text("\(hold.used()) pallets · \(hold.payload()) t").font(WakeInk.headline)
            LabeledContent("Blocked access", value: "\(hold.blockedMinutes()) extra min")
            LabeledContent("Care until due", value: "$\(hold.bill(daysTo: voyage.day, care: station.plan.care))")
        } footer: {
            Text("Inspect the opening stacks to request returns. Last loaded sits by the hatch. Obstructing pallets add three minutes each.")
        }
    }

    private func protection() -> some View {
        Section {
            Toggle("Pad fragile shipments", isOn: $station.plan.care.padding)
            Toggle("Boost cooling", isOn: $station.plan.care.cooling)
            Toggle("Insure new shipments", isOn: $station.plan.care.insurance)
        } footer: {
            Text("Padding costs $1 and extra cooling $2 per affected pallet per day. Insurance costs 10% at pickup and limits damage claims to $10.")
        }
    }

    private func compartment(_ bay: FreightBay, hold: FreightHold) -> some View {
        Section(bay.rawValue) {
            LabeledContent("Free capacity", value: "\(hold.free(bay)) slots · \(hold.spareWeight(bay)) t")
            ForEach(hold.inBay(bay).reversed()) { load in shipment(load, hold: hold) }
        }
    }

    private func shipment(_ load: FreightLoad, hold: FreightHold) -> some View {
        DisclosureGroup("\(load.contract.kind.rawValue) · \(load.quality)%") {
            Text(load.contract.route(voyage))
            Text(load.insured ? "Insured" : "Standard liability")
            LabeledContent("Access", value: "\(hold.obstruction(load)) in front")
            LabeledContent("Value before further costs", value: "$\(load.net(arriving: voyage.day))")
            if let reason = load.warning(on: voyage.day) { Text(reason).foregroundStyle(WakeInk.orange) }
            if !after { actions(load) }
        }
    }

    @ViewBuilder private func actions(_ load: FreightLoad) -> some View {
        if load.contract.due > voyage.day {
            let cost = load.contract.earlyReturn(on: voyage.day)
            Button(station.plan.release.contains(load.id) ? "Cancel early return" : "Request early return · $\(cost) today") {
                station.plan.flagReturn(load.id)
            }
        }
        let fixed = station.plan.expressID == load.id
        Button(fixed ? "Clear priority" : "First when due") { station.plan.expressID = fixed ? nil : load.id }
    }
}
