import SwiftUI
import Charts

struct TradePanel<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        List { content() }
            .scrollContentBackground(.hidden).background(WakeInk.paper)
            .foregroundStyle(WakeInk.navy).tint(WakeInk.teal)
            .navigationBarTitleDisplayMode(.inline)
    }
}

struct MarketConsole: View {
    @Binding var station: MarketStation
    let voyage: WakeVoyage

    var body: some View {
        let audience = MarketAudience(voyage)
        let run = station.simulate(audience)
        TradePanel {
            sales(run)
            Section("Merchandising") {
                NavigationLink { MarketShelves(station: $station, audience: audience) } label: {
                    Label("Shelf plan & prices", systemImage: "storefront")
                }.accessibilityIdentifier("trade.shelves")
                NavigationLink { MarketSupply(station: $station, audience: audience) } label: {
                    Label("Supply contracts", systemImage: "shippingbox")
                }.accessibilityIdentifier("trade.supplier")
                NavigationLink { MarketFloor(station: $station, audience: audience) } label: {
                    Label("Opening hours & rewards", systemImage: "person.2")
                }.accessibilityIdentifier("trade.floor")
                NavigationLink { MarketExperiment(station: $station, audience: audience) } label: {
                    Label("Campaign studio", systemImage: "megaphone")
                }.accessibilityIdentifier("trade.campaign")
            }
            records(run)
        }
    }

    private func sales(_ run: MarketDay) -> some View {
        Section {
            Text("Trading result").font(WakeInk.instrument).foregroundStyle(WakeInk.orange)
            Text("$\(run.tally.profit())").font(WakeInk.deckTitle)
            Text("\(run.tally.units) units · \(run.tally.satisfaction())% satisfaction")
            Text(run.headline()).font(.footnote).foregroundStyle(WakeInk.muted)
        } footer: {
            Text("Boutiques run a separate trading account. A quarter of profit offsets the $42 ship fee. Losses increase the fee, up to $180.")
        }
    }

    private func records(_ run: MarketDay) -> some View {
        Section("Accounts") {
            NavigationLink("Today’s sales") { RetailDaySheet(tally: run.tally) }.accessibilityIdentifier("trade.sales")
            NavigationLink("Risk review") { MarketStress(station: $station, voyage: voyage) }.accessibilityIdentifier("trade.risk")
            NavigationLink("Trading outlook") { RetailForward(station: station, voyage: voyage) }
                .accessibilityIdentifier("trade.outlook")
            if !station.log.isEmpty {
                NavigationLink("Closed trades") { RetailArchive(report: MarketReport(days: station.log)) }
            }
        }
    }
}

private struct MarketShelves: View {
    @Binding var station: MarketStation
    let audience: MarketAudience
    @State private var goal = RetailGoal.earnings
    @State private var proposal: MarketTrial?

    var body: some View {
        TradePanel {
            Section {
                LabeledContent("Empty display slots", value: "\(station.plan.vacant) / 16")
                Button("Divide shelf space evenly") { station.plan.distributeEvenly(); proposal = nil }
                    .accessibilityIdentifier("market.even")
                optimizers()
            } footer: {
                Text("All lines stay visible in the editor. Zero slots hides an item from guests. Earlier lines take priority for deliveries and checkouts.")
            }
            Section("Shop order") {
                ForEach(station.plan.displays) { line in link(line) }
            }
        }.navigationTitle("Shelf plan")
            .onChange(of: station.plan) { proposal = nil }
    }

    private func link(_ row: MarketDisplay) -> some View {
        NavigationLink {
            MarketProduct(station: $station, audience: audience, item: row.item)
        } label: {
            VStack(alignment: .leading) {
                Text(row.item.rawValue).font(.headline)
                Text("$\(row.price) · \(row.slots) slots · \(station.stores.balance(row.item).units) on hand")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(WakeInk.muted)
            }
        }.accessibilityIdentifier("trade.sku.\(row.item.rawValue)")
    }

    @ViewBuilder private func optimizers() -> some View {
        Picker("Goal", selection: $goal) {
            ForEach(RetailGoal.allCases, id: \.self) { Text($0.rawValue) }
        }.onChange(of: goal) { proposal = nil }
        Button("Suggest window layout") {
            proposal = RetailLab(station: station, audience: audience, goal: goal).allocate()
        }
        if let proposal {
            Text(proposal.plan.displays.map { "\($0.item.rawValue) \($0.slots)" }.joined(separator: " · ")).font(.footnote)
            Text(proposal.changes(from: station.simulate(audience).tally)).font(.footnote)
            Button("Apply suggested layout") {
                for row in proposal.plan.displays {
                    var current = station.plan.display(row.item)
                    current.slots = row.slots
                    if let i = station.plan.displays.firstIndex(where: { $0.item == row.item }) {
                        station.plan.displays[i] = current
                    }
                }
                self.proposal = nil
            }
        }
    }
}

private struct MarketProduct: View {
    @Binding var station: MarketStation
    let audience: MarketAudience
    let item: Merchandise

    var body: some View {
        let row = station.plan.display(item)
        TradePanel {
            edit(row)
            prospects(row)
            priceStudy()
        }.navigationTitle(item.rawValue)
    }

    private func field(_ path: WritableKeyPath<MarketDisplay, Int>) -> Binding<Int> {
        Binding(get: { station.plan.display(item)[keyPath: path] }, set: { value in
            var latest = station.plan.display(item)
            latest[keyPath: path] = value
            station.plan.update(latest)
        })
    }

    private func edit(_ row: MarketDisplay) -> some View {
        Section("Display") {
            Stepper("Price · $\(row.price)", value: field(\.price), in: row.allowedPrices())
            Stepper("Slots · \(row.slots)", value: field(\.slots), in: 0...min(4, row.slots + station.plan.vacant))
            Stepper("Restock to \(row.target)", value: field(\.target), in: 0...30)
            Button("Make first priority") { station.plan.leadWith(item) }.disabled(station.plan.displays.first?.item == item)
            Button("Retire from display") { station.plan.clearShelf(item) }.disabled(row.slots + row.target == 0)
        }
    }

    private func prospects(_ row: MarketDisplay) -> some View {
        Section("Buyer profile") {
            LabeledContent("List price", value: "$\(item.list)")
            LabeledContent("Interest after weather", value: "\(audience.initialInterest(item))")
            LabeledContent("Expected requests", value: "\(audience.expected(row, plan: station.plan, club: station.club))")
            if let lead = audience.strongest(item) { Text("Most interest from \(lead.rawValue.lowercased()).") }
            ForEach(HotelParty.allCases) { party in
                LabeledContent(party.rawValue, value: "\(audience.share(party, buying: item)) likely")
            }
        }
    }

    private func priceStudy() -> some View {
        let trials = RetailLab(station: station, audience: audience, goal: .earnings).priceCurve(for: item)
        return Section("Price by total shop profit") {
            ForEach(trials.prefix(5)) { trial in
                Button { station.plan.update(trial.plan.display(item)) } label: {
                    LabeledContent(trial.name, value: "$\(trial.tally.profit()) profit")
                }
            }
        }
    }
}

private struct MarketSupply: View {
    @Binding var station: MarketStation
    let audience: MarketAudience
    @State private var buffer = 10

    var body: some View {
        let lab = RetailLab(station: station, audience: audience, goal: .earnings)
        let invoice = station.simulate(audience).tally.invoice
        TradePanel {
            funds(invoice)
            targets(lab)
            Section("Select supplier") {
                ForEach(lab.contracts()) { option in supplier(option) }
            }
            Section("Delivery lines") {
                ForEach(invoice.lots) { line in delivery(line) }
            }
        }.navigationTitle("Supply contracts")
    }

    private func funds(_ invoice: MarketInvoice) -> some View {
        Section {
            LabeledContent("Opening cash", value: "$\(station.stores.cash)")
            LabeledContent("Hold space", value: "\(station.stores.usage()) / \(MarketStores.capacity)")
            Stepper("Daily limit · $\(station.plan.budget)", value: $station.plan.budget, in: 0...550, step: 10)
            LabeledContent("Invoice", value: "$\(invoice.charge) · \(invoice.volume()) units")
            Text(audience.call.restrictions() ?? invoice.constraint(station.stores)).foregroundStyle(WakeInk.muted)
        } footer: {
            Text("Only full packs up to the target level are billed. Repeated purchases improve supplier standing. A missed order lowers it.")
        }
    }

    private func targets(_ lab: RetailLab) -> some View {
        let needs = lab.demandToPier(buffer: buffer)
        return Section("Demand until next delivery") {
            Stepper("Safety margin · \(buffer)%", value: $buffer, in: 0...50, step: 5)
            Text(station.plan.displays.map { "\($0.item.rawValue) \(needs[$0.item] ?? 0)" }.joined(separator: " · ")).font(.footnote)
            Button("Use forecast targets") { station.plan.applyTargets(needs) }
        }
    }

    private func supplier(_ option: MarketTrial) -> some View {
        let source = option.plan.supplier
        let bill = option.tally.invoice
        return Button { station.plan.supplier = source } label: {
            VStack(alignment: .leading, spacing: 5) {
                Label(option.name, systemImage: station.plan.supplier == source ? "checkmark.circle.fill" : "circle")
                Text("Packs of \(source.pack) · $\(source.fee) fee · \(station.stores.reputation[source, default: 0])/100 standing")
                Text("$\(bill.charge) today · \(bill.volume()) of \(bill.capacity) units")
            }.font(.subheadline)
        }
    }

    private func delivery(_ line: MarketDelivery) -> some View {
        VStack(alignment: .leading) {
            LabeledContent(line.item.rawValue, value: "\(line.units) / \(line.requested)")
            Text("$\(line.rate) each · \(line.units * line.item.footprint) space · $\(line.unfilledValue()) unfilled")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }
}
