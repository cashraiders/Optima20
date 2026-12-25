import SwiftUI
import Charts

struct MarketFloor: View {
    @Binding var station: MarketStation
    let audience: MarketAudience

    var body: some View {
        let run = station.simulate(audience)
        TradePanel {
            counters(run)
            loyalty(run)
            alternatives()
        }.navigationTitle("Shop floor")
    }

    private func counters(_ run: MarketDay) -> some View {
        Section {
            Picker("Opening", selection: $station.plan.shift) {
                ForEach(MarketShift.allCases) { Text($0.rawValue).tag($0) }
            }
            Stepper("\(station.plan.clerks) per counter", value: $station.plan.clerks, in: 1...3)
            Toggle("Gift wrapping", isOn: $station.plan.wrap)
            Text(run.queue.unspentCapacity())
        } footer: {
            Text("Crew coverage supports \(min(3, 1 + audience.call.hands / 2)) per counter. Extra staff are still paid. Wrapping costs $1 each and slows the gift line.")
        }
    }

    private func loyalty(_ run: MarketDay) -> some View {
        Section {
            Toggle("Offer signup bonus", isOn: $station.plan.joinBonus)
            Toggle("Accept vouchers", isOn: $station.plan.redeem)
            LabeledContent("Members", value: "\(station.club.members) → \(run.club.members)")
            LabeledContent("Vouchers", value: "$\(station.club.vouchers) → $\(run.club.vouchers)")
            Text("\(run.tally.joined) joined · \(run.tally.lapsed) left · $\(run.tally.redeemed) redeemed")
        } header: { Text("Circle rewards") } footer: {
            Text("Each $12 spent earns $1 for later use. Bonuses add $1 per signup. Vouchers expire after final checkout.")
        }
    }

    private func alternatives() -> some View {
        let choices = RetailLab(station: station, audience: audience, goal: .coverage).roster()
        return Section("Shifts by fulfillment") {
            ForEach(choices) { trial in
                Button {
                    station.plan.shift = trial.plan.shift
                    station.plan.clerks = trial.plan.clerks
                } label: {
                    LabeledContent(trial.name, value: "\(trial.tally.missed()) missed")
                }
            }
        }
    }
}

struct MarketExperiment: View {
    @Binding var station: MarketStation
    let audience: MarketAudience
    @State private var goal = RetailGoal.earnings

    var body: some View {
        let lab = RetailLab(station: station, audience: audience, goal: goal)
        TradePanel {
            choices()
            Section("Test alternatives") {
                Picker("Rank by", selection: $goal) {
                    ForEach(RetailGoal.allCases, id: \.self) { Text($0.rawValue) }
                }
                ForEach(lab.campaigns()) { trial in compare(trial) }
            }
        }.navigationTitle("Campaign studio")
    }

    private func choices() -> some View {
        Section {
            Picker("Campaign", selection: $station.plan.campaign) {
                ForEach(MarketCampaign.allCases) { Text($0.rawValue).tag($0) }
            }
            if station.plan.campaign == .pair || station.plan.campaign == .window {
                Picker("Feature", selection: $station.plan.feature) {
                    ForEach(Merchandise.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            Text(station.plan.programNote()).font(.footnote)
            LabeledContent("Promotion cost", value: "$\(station.plan.campaign.expenses(audience.guests))")
        }
    }

    private func compare(_ trial: MarketTrial) -> some View {
        Button {
            station.plan = trial.plan
        } label: {
            VStack(alignment: .leading) {
                Text(trial.name).font(.headline)
                Text("$\(trial.tally.profit()) profit · \(trial.tally.units) units · \(trial.tally.joined) joined")
                    .font(.subheadline.monospacedDigit())
            }
        }.disabled(trial.plan == station.plan)
    }
}

struct RetailDaySheet: View {
    let tally: MarketTally

    var body: some View {
        TradePanel {
            summary()
            Section("Sale lines") {
                ForEach(tally.sales) { row in line(row) }
            }
            recovery()
        }.navigationTitle("Day \(tally.day) sales")
    }

    private func summary() -> some View {
        Section("Profit and loss") {
            LabeledContent("Receipts after discounts", value: "$\(tally.netSales)")
            LabeledContent("Cost of goods sold", value: "$\(tally.costOfGoods())")
            LabeledContent("Operating costs", value: "$\(tally.runningCost)")
            LabeledContent("Supplier fee", value: "$\(tally.invoice.charge - tally.invoice.goods)")
            LabeledContent("Write-down", value: "$\(tally.loss)")
            LabeledContent("Trading result", value: "$\(tally.profit())").bold()
        }
    }

    private func line(_ sale: RetailSale) -> some View {
        DisclosureGroup("\(sale.item.rawValue) · \(sale.sold)/\(sale.requested)") {
            LabeledContent("Checkout total", value: "$\(sale.turnover)")
            LabeledContent("Pair discount", value: "$\(sale.rebate)")
            LabeledContent("Average margin", value: "$\(sale.unitMargin())")
            LabeledContent("Potential lost sales", value: "$\(sale.lostSales())")
            Text(sale.explanation()).font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    @ViewBuilder private func recovery() -> some View {
        if tally.final {
            Section("Final clearance") {
                Text("Unsold stock returned for $\(tally.recovery). Each unit earns up to a third of list price, capped by carrying value.")
            }
        }
    }
}

struct RetailForward: View {
    let station: MarketStation
    let voyage: WakeVoyage
    @State private var traffic = RetailTraffic.normal

    var body: some View {
        let forecast = MarketProjection.predict(voyage, station: station, traffic: traffic)
        TradePanel {
            controls(forecast)
            gaps(forecast)
            Section("Projected days") {
                ForEach(forecast.rows, id: \.tally.day) { row in open(row) }
            }
        }.navigationTitle("Trading outlook")
    }

    private func controls(_ forecast: MarketProjection) -> some View {
        Section {
            Picker("Traffic", selection: $traffic) {
                ForEach(RetailTraffic.allCases, id: \.self) { Text($0.rawValue) }
            }.pickerStyle(.segmented)
            LabeledContent("Ship fees", value: "$\(forecast.contributions())")
            if let low = forecast.lowCash() {
                LabeledContent("Lowest closing cash", value: "$\(low.stores.cash) · Day \(low.tally.day)")
            }
        } footer: {
            Text("Keeps today’s mood and other desks fixed. Includes planned deliveries, port delays and final clearance.")
        }
    }

    private func gaps(_ forecast: MarketProjection) -> some View {
        Section("First stockout") {
            ForEach(Merchandise.allCases) { item in
                LabeledContent(item.rawValue, value: forecast.stockout(item).map { "Day \($0)" } ?? "Covered")
            }
        }
    }

    private func open(_ run: MarketDay) -> some View {
        NavigationLink {
            RetailDaySheet(tally: run.tally)
        } label: {
            VStack(alignment: .leading) {
                Text("Day \(run.tally.day) · $\(run.tally.profit()) profit")
                Text(run.headline()).font(.footnote).foregroundStyle(WakeInk.muted)
            }
        }
    }
}

struct RetailArchive: View {
    let report: MarketReport
    @State private var sort = RetailSort.earnings

    var body: some View {
        TradePanel {
            totals()
            Section("Product performance") {
                Picker("Rank by", selection: $sort) {
                    ForEach(RetailSort.allCases, id: \.self) { Text($0.rawValue) }
                }
                ForEach(report.rank(sort)) { row in performance(row) }
            }
            Section("Closed days") {
                ForEach(report.days.reversed()) { tally in
                    NavigationLink("Day \(tally.day) · $\(tally.profit()) profit") { RetailDaySheet(tally: tally) }
                }
            }
        }.navigationTitle("Closed trades")
    }

    private func totals() -> some View {
        let series = report.cumulative()
        return Section("Cumulative profit") {
            Text("$\(report.results())").font(WakeInk.deckTitle)
            Chart(Array(series.indices), id: \.self) { i in
                BarMark(x: .value("Day", "\(report.days[i].day)"), y: .value("Profit", series[i]))
                    .foregroundStyle(series[i] >= 0 ? WakeInk.teal : WakeInk.orange)
            }.frame(height: 110)
            Text("$\(report.netSales()) net · \(report.grossMargin())% gross margin")
            if let best = report.best() { Text("Peak · Day \(best.day) with $\(best.profit())") }
            ShareLink(item: report.statement()) { Label("Share accounts", systemImage: "square.and.arrow.up") }
        }
    }

    private func performance(_ row: RetailLineStats) -> some View {
        DisclosureGroup(row.item.rawValue) {
            LabeledContent("Units sold", value: "\(row.volume())")
            LabeledContent("Margin", value: "$\(row.margin())")
            LabeledContent("Average price", value: row.effectivePrice().formatted(.currency(code: "USD")))
            LabeledContent("Lost sales", value: "$\(row.unmet())")
            LabeledContent("Fulfillment", value: "\(row.conversion())%")
            LabeledContent("Availability", value: "\(row.availability())%")
        }
    }
}
