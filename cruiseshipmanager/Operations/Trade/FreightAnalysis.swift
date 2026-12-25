import SwiftUI
import Charts

struct FreightSchedule: View {
    @Binding var station: FreightStation
    let voyage: WakeVoyage

    var body: some View {
        let call = TradeCall(voyage)
        let row = station.report(voyage)
        TradePanel {
            staffing(call)
            capacity(row)
            arrivals(row)
            schedule()
        }.navigationTitle("Crane schedule")
    }

    private func staffing(_ call: TradeCall) -> some View {
        Section {
            Stepper("\(station.plan.gangs) crane teams", value: $station.plan.gangs, in: 1...3)
            Toggle("Extended hire", isOn: $station.plan.extended)
            Toggle("Quiet lifts", isOn: $station.plan.quiet)
            Picker("Discharge first", selection: $station.plan.priority) {
                ForEach(FreightPriority.allCases, id: \.self) { Text($0.rawValue) }
            }
        } header: { Text(call.place) } footer: {
            Text("Available crew support \(min(3, 1 + call.hands / 2)) teams. All hired teams are billed at accessible piers. Quiet lifts take 25% longer.")
        }
    }

    private func capacity(_ row: FreightReceipt) -> some View {
        let limit = row.shift.liftLimit(row.plan)
        return Section("Today’s allocation") {
            LabeledContent("Hire", value: "$\(row.shift.hire(row.plan))")
            LabeledContent("Lift time", value: "\(row.minutes()) / \(limit) min")
            if limit > 0 { ProgressView(value: Double(row.minutes()), total: Double(limit)) }
            LabeledContent("Noise impact", value: "\(row.shift.noise(row.plan, minutes: row.minutes())) mood")
        }
    }

    @ViewBuilder private func arrivals(_ row: FreightReceipt) -> some View {
        if row.count(.wait) > 0 {
            Section("Waiting for a crane") {
                ForEach(row.moves.filter { $0.action == .wait }) { move in
                    Button { station.plan.expressID = move.id } label: {
                        VStack(alignment: .leading) {
                            Text("Prioritize " + move.contract.kind.rawValue)
                            Text(move.note).font(.footnote)
                        }
                    }.disabled(station.plan.expressID == move.id)
                }
            }
        }
    }

    private func schedule() -> some View {
        Section("Upcoming windows") {
            ForEach(TradeCall.calendar(voyage), id: \.day) { call in
                let shift = FreightShift(call)
                VStack(alignment: .leading) {
                    LabeledContent("D\(call.day) · \(call.place)", value: "\(shift.liftLimit(station.plan)) min")
                    Text(call.restrictions() ?? "\(call.minutes) min alongside · \(call.air.outlook())")
                        .font(.footnote).foregroundStyle(WakeInk.muted)
                }
            }
        }
    }
}

struct FreightPorts: View {
    let station: FreightStation
    let voyage: WakeVoyage

    var body: some View {
        let exchange = FreightExchange(voyage)
        let lanes = exchange.lanes(from: voyage.day)
        TradePanel {
            if lanes.isEmpty {
                Section("Pickup calendar") {
                    Text("No new contracts before arrival. Remaining consignments discharge at the terminal.")
                }
            }
            ForEach(lanes) { lane in port(lane) }
            Section("Already aboard") {
                if station.hold.loads.isEmpty { Text("No carryover.") }
                ForEach(station.hold.sortedByDue()) { load in
                    Text(load.contract.kind.rawValue + " · " + load.contract.route(voyage))
                }
            }
        }.navigationTitle("Port lanes")
    }

    private func port(_ lane: FreightLane) -> some View {
        Section {
            Text("Day \(lane.due) · \(TradeCall.place(lane.due, on: voyage))").font(WakeInk.headline)
            Text("\(lane.demand()) pallets offered · \(lane.coldShare())% chilled")
            LabeledContent("Eligible gross", value: "$\(lane.potential(standing: station.standing))")
            if let best = lane.fastest() { Text("Shortest · \(best.kind.rawValue) from day \(best.pickup)") }
            DisclosureGroup("Origin calls") {
                ForEach(lane.cargo) { item in origin(item) }
            }
        } footer: {
            Text("Total open market before your capacity and transfer limits.")
        }
    }

    private func origin(_ item: FreightContract) -> some View {
        VStack(alignment: .leading) {
            LabeledContent("D\(item.pickup) · \(item.kind.rawValue)", value: "$\(item.reward(arriving: item.due))")
            Text(TradeCall.place(item.pickup, on: voyage) + " · \(item.pallets) pallets · \(item.badge) standing")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }
}

struct FreightSheet: View {
    let row: FreightReceipt
    let voyage: WakeVoyage

    var body: some View {
        TradePanel {
            summary()
            Section("Transfer tickets") {
                if row.moves.isEmpty { Text("No transfer activity today.") }
                ForEach(row.moves) { move in ticket(move) }
            }
        }.navigationTitle("Day \(row.day) freight")
    }

    private func summary() -> some View {
        Section(TradeCall.place(row.day, on: voyage)) {
            LabeledContent("Receipts", value: "$\(row.gross())")
            LabeledContent("Hold expenses", value: "$\(row.storage)")
            LabeledContent("Hire and transfers", value: "$\(row.cost() - row.storage - row.losses())")
            LabeledContent("Claims", value: "$\(row.losses())")
            LabeledContent("Trading result", value: "$\(row.net())").bold()
            if let message = row.bottleneck() { Text(message).foregroundStyle(WakeInk.orange) }
        }
    }

    private func ticket(_ move: FreightMove) -> some View {
        DisclosureGroup(move.contract.kind.rawValue + " · " + move.action.rawValue) {
            Text(move.contract.route(voyage))
            Text(move.ticket())
            if let bay = move.bay { LabeledContent("Location", value: bay.rawValue) }
            LabeledContent("Claim", value: "$\(move.damage)")
            LabeledContent("Standing effect", value: "\(move.reliability())")
        }
    }
}

struct FreightOutlook: View {
    @Binding var station: FreightStation
    let voyage: WakeVoyage
    @State private var choices: [FreightScenario] = []
    @State private var working = false

    var body: some View {
        let report = station.project(voyage, plan: station.plan)
        TradePanel {
            projections(report)
            alternatives(report)
            Section("Future manifests") {
                ForEach(report.rows) { row in
                    NavigationLink("Day \(row.day) · \(row.occupancy) aboard · $\(row.net())") {
                        FreightSheet(row: row, voyage: voyage)
                    }
                }
            }
        }.navigationTitle("Transfer outlook")
    }

    private func projections(_ report: FreightResults) -> some View {
        Section {
            LabeledContent("Ship fees", value: "$\(report.shipFee())")
            LabeledContent("Mood before funding", value: "\(report.guestEffect())")
            LabeledContent("Profit", value: "$\(report.tradingResult())")
            LabeledContent("Relay transfers", value: "\(report.deliveries(.relay))")
        } footer: {
            Text("Projects freight by schedule with today’s crew, berth and engine settings. The terminal relays all final overflow at extra cost.")
        }
    }

    private func alternatives(_ report: FreightResults) -> some View {
        Section("Compare lift plans") {
            Button("Rank by on-time delivery") { compare() }.disabled(working)
            if working { ProgressView() }
            ForEach(choices) { option in
                Button {
                    station.plan = option.plan
                } label: {
                    VStack(alignment: .leading) {
                        Text(option.id)
                        Text(option.costChange(from: report)).font(.footnote)
                    }
                }.disabled(option.plan == station.plan)
            }
        }
    }

    private func compare() {
        working = true
        let baseline = station
        let route = voyage
        Task {
            let comparison = Task.detached(priority: .userInitiated) {
                FreightScenario.compare(baseline, voyage: route)
            }
            choices = await comparison.value
            working = false
        }
    }
}

struct FreightHistory: View {
    let report: FreightResults
    let voyage: WakeVoyage
    @State private var filter = FreightKind.mail
    @State private var exceptions = false

    var body: some View {
        TradePanel {
            chart()
            financials()
            track()
            closed()
        }.navigationTitle("Freight history")
    }

    private func chart() -> some View {
        Section("Standing") {
            Chart(report.rows) { day in
                BarMark(x: .value("Day", "\(day.day)"), y: .value("Standing", day.standing)).foregroundStyle(WakeInk.teal)
            }.chartYScale(domain: 0...100).frame(height: 110)
            if let best = report.peak() { Text("Peak load · \(best.occupancy) pallets on day \(best.day)") }
            LabeledContent("Crane use", value: "\(report.utilization())%")
            LabeledContent("On time", value: report.punctuality().map { "\($0)%" } ?? "No deliveries")
        }
    }

    private func financials() -> some View {
        Section("Closed earnings") {
            LabeledContent("Revenue", value: "$\(report.income())")
            LabeledContent("Crane hire", value: "$\(report.craneExpense())")
            LabeledContent("Storage", value: "$\(report.storageExpense())")
            LabeledContent("Claims", value: "$\(report.totalDamages())")
            LabeledContent("All costs", value: "$\(report.expense())")
            ShareLink(item: report.statement()) { Label("Share freight ledger", systemImage: "square.and.arrow.up") }
        }
    }

    private func track() -> some View {
        let contracts = report.contracts(filter)
        return Section("Trace a shipment") {
            Picker("Category", selection: $filter) {
                ForEach(FreightKind.allCases) { Text($0.rawValue).tag($0) }
            }
            if contracts.isEmpty { Text("No matching transfers.") }
            ForEach(contracts) { cargo in
                DisclosureGroup(cargo.route(voyage)) {
                    ForEach(report.trace(cargo.id)) { event in
                        Text("Day \(event.day) · \(event.move.action.rawValue) · \(event.move.ticket())")
                    }
                }
            }
        }
    }

    private func closed() -> some View {
        let rows = exceptions ? report.exceptions() : report.rows
        return Section("Receipts") {
            Toggle("Only exceptions", isOn: $exceptions)
            if rows.isEmpty { Text("No exceptions recorded.") }
            ForEach(rows.reversed()) { row in
                NavigationLink("Day \(row.day) · $\(row.net())") { FreightSheet(row: row, voyage: voyage) }
            }
        }
    }
}
