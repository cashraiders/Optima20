import SwiftUI

struct GalleyForecastDesk: View {
    @Binding var station: GalleyStation
    let voyage: WakeVoyage
    @State private var appetite: GalleyAppetite = .expected
    @State private var span = 3
    @State private var food: GalleyFood = .beans
    @State private var confirmation: String?

    var body: some View {
        let outlook = GalleyOutlook.project(station, voyage: voyage, days: span, appetite: appetite)
        GalleySheet(title: "Supply outlook") {
            assumptions(outlook)
            trajectory(outlook)
            shortages(outlook)
            ledgerBalance(outlook)
            replenishment(outlook)
        }
    }

    private func assumptions(_ outlook: GalleyOutlook) -> some View {
        Section {
            Picker("Turnout", selection: $appetite) { ForEach(GalleyAppetite.allCases) { Text($0.rawValue).tag($0) } }
            Stepper("Forecast horizon · \(span) days", value: $span, in: 1...4)
            LabeledContent("Watches available", value: String(outlook.watches.count))
        } footer: { Text("Projects the current menu, crew and confirmed deliveries through arrival. Later incidents and new purchases are outside this projection.") }
    }

    private func trajectory(_ outlook: GalleyOutlook) -> some View {
        Section("Service trajectory") {
            ForEach(outlook.watches, id: \.receipt.day) { watch in
                LabeledContent("Day \(watch.receipt.day)", value: "\(watch.receipt.served)/\(watch.receipt.demand) covers")
            }
            if let lowest = outlook.lowestFill() {
                LabeledContent("Lowest coverage", value: "\(lowest.fulfillment())% · day \(lowest.day)")
            }
            LabeledContent("Meals with unserved guests", value: String(outlook.mealsAtRisk()))
        }
    }

    private func shortages(_ outlook: GalleyOutlook) -> some View {
        let gaps = outlook.shortages()
        return Section("Stock gaps against batch orders") {
            if gaps.isEmpty { Text("The available stock covers every planned batch.").foregroundStyle(WakeInk.teal) }
            ForEach(gaps) { gap in
                LabeledContent(gap.food.rawValue, value: "\(gap.units) units · from day \(gap.day)")
            }
        }
    }

    private func ledgerBalance(_ outlook: GalleyOutlook) -> some View {
        Section("End-of-window inventory") {
            Picker("Ingredient", selection: $food) { ForEach(GalleyFood.allCases) { Text($0.rawValue).tag($0) } }
            LabeledContent("Ready at next opening", value: "\(outlook.stockAtHorizon(food)) units")
        }
    }

    private func replenishment(_ outlook: GalleyOutlook) -> some View {
        let suggestion = GalleyRestockSuggestion.firstFeasible(outlook: outlook, book: station.orders, day: voyage.day, end: voyage.days)
        return Section {
            if let suggestion {
                Text("\(suggestion.food.rawValue) · first gap on day \(suggestion.needDay)").font(.headline)
                Text("\(suggestion.carrier.rawValue) can bring \(suggestion.cases * 6) units by day \(suggestion.carrier.due(after: voyage.day)).")
                Button("Add to order book · $\(suggestion.cost())") {
                    if station.confirmSuggestion(suggestion, voyage: voyage) {
                        confirmation = "\(suggestion.cases) cases of \(suggestion.food.rawValue.lowercased()) added."
                    }
                }
            } else { Text("No replenishment compatible with the forecast and receiving allowance.").foregroundStyle(WakeInk.muted) }
            if let confirmation { Text(confirmation).font(.footnote).foregroundStyle(WakeInk.teal) }
        } header: { Text("Feasible replenishment") }
    }
}

struct GalleyAuditDesk: View {
    @Binding var station: GalleyStation
    let voyage: WakeVoyage

    var body: some View {
        let run = station.preview(voyage)
        let trend = GalleyTrend(receipts: station.receipts)
        GalleySheet(title: "Quality & waste") {
            passStandards()
            mealChecks(run)
            wasteStatement(run.receipt)
            passageTotals(trend)
            receiptArchive()
        }
    }

    private func passStandards() -> some View {
        Section {
            Picker("Tasting checks", selection: $station.cooking.finish) {
                ForEach(GalleyFinish.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Unplated surplus", selection: $station.surplus) {
                ForEach(GalleySurplus.allCases) { Text($0.rawValue).tag($0) }
            }
        } header: { Text("Service standards") }
        footer: { Text("Tasting uses kitchen time. The crew mess can take two spare portions per dining team member per meal. A late counter can serve up to eight guests from unplated surplus.") }
    }

    private func mealChecks(_ run: GalleyWatchRun) -> some View {
        Section("Expected quality checks") {
            ForEach(run.tickets) { ticket in
                VStack(alignment: .leading, spacing: 4) {
                    Text(ticket.meal.rawValue).font(.headline)
                    Text("\(ticket.shortCovers()) unserved · \(ticket.plantGap()) plant-based requests uncovered")
                    Text("\(ticket.crewServed) crew portions · \(ticket.lateServed) late covers · \(ticket.discardedPortions()) spare portions discarded")
                        .font(.footnote).foregroundStyle(WakeInk.muted)
                }
            }
        }
    }

    private func wasteStatement(_ receipt: GalleyReceipt) -> some View {
        Section("Projected handover") {
            LabeledContent("Unplated portions to discard", value: String(receipt.plateWaste))
            LabeledContent("Stock units written off", value: String(receipt.stockWaste))
            LabeledContent("Of those, manually written off", value: String(station.discardedToday))
            LabeledContent("Stock units landed", value: String(receipt.landed))
            LabeledContent("Freight and operations invoice", value: "$\(receipt.charge)")
        }
    }

    private func passageTotals(_ trend: GalleyTrend) -> some View {
        let totals = trend.totals()
        let waste = trend.wasteTotals()
        return Section("Closed watches") {
            if station.receipts.isEmpty {
                Text("Close a watch to start the galley ledger.").foregroundStyle(WakeInk.muted)
            } else {
                LabeledContent("Served / requested", value: "\(totals.covers) / \(totals.orders)")
                if let expense = trend.costPerCover() {
                    LabeledContent("Invoice per guest served", value: expense.formatted(.currency(code: "USD")))
                }
                LabeledContent("Recovered portions", value: String(waste.recovered))
                LabeledContent("Discarded portions / stock units", value: "\(waste.plates) / \(waste.stock)")
                if let day = trend.largestWriteOff() { LabeledContent("Highest stock write-off", value: "Day \(day.day) · \(day.stockWaste) units") }
                if let delta = trend.latestChange() { LabeledContent("Coverage since prior watch", value: "\(delta.formatted(.number.sign(strategy: .always()))) pp") }
            }
        }
    }

    private func receiptArchive() -> some View {
        Section("Galley receipts") {
            if station.receipts.isEmpty { Text("No receipts posted yet.").foregroundStyle(WakeInk.muted) }
            ForEach(station.receipts.reversed()) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    Text("Day \(entry.day) · \(entry.fulfillment())% covered").font(.headline)
                    Text("\(entry.served)/\(entry.demand) served · \(entry.meanWait) min wait · $\(entry.charge) galley invoice")
                    Text("\(entry.stockWaste) stock units written off · \(entry.plateWaste) surplus portions discarded")
                        .font(.footnote).foregroundStyle(WakeInk.muted)
                }
            }
        }
    }
}
