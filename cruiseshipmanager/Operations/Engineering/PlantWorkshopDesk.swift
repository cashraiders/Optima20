import SwiftUI

struct PlantMaintenanceDesk: View {
    @Binding var station: PlantStation
    let voyage: WakeVoyage

    var body: some View {
        let context = PlantConditions(voyage)
        let shift = station.workshop.planShift(context)
        List {
            Section("Technician watch") {
                Toggle("Extend the technician shift", isOn: $station.workshop.overtime)
                PlantReading("Available hours", value: "\(station.workshop.labourBudget(context)) h · \(context.technicians) technicians")
                PlantReading("Assigned / unassigned", value: "\(shift.worked) / \(shift.unassigned) h")
                PlantReading("Completed work orders", value: String(station.workshop.completed))
                Text("An assigned machine is offline during that watch. Parts are issued when work first starts.")
                    .font(.footnote).foregroundStyle(WakeInk.muted)
            }
            queueSection(shift)
            Section("Equipment survey") {
                ForEach(PlantMachine.allCases) { machine in
                    NavigationLink { PlantJobEditor(station: $station, voyage: voyage, machine: machine) } label: { conditionRow(machine) }
                }
            }
            Section {
                NavigationLink { PlantStoresDesk(station: $station, voyage: voyage) } label: { Label("Spares & requisitions", systemImage: "shippingbox") }
            }
        }.plantDeskStyle("Maintenance bay")
    }

    private func queueSection(_ shift: PlantShift) -> some View {
        Section("Work queue") {
            if station.workshop.jobs.isEmpty {
                Text("No open orders. Select a machine to schedule work.").foregroundStyle(WakeInk.muted)
            }
            ForEach(station.workshop.rankedOrders()) { order in
                NavigationLink { PlantJobEditor(station: $station, voyage: voyage, machine: order.machine) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(order.machine.rawValue).font(.headline)
                        Text("Day \(order.due) · P\(order.priority) · \(order.scope.rawValue)").font(.subheadline)
                        Text(shift.status(order)).font(.footnote).foregroundStyle(WakeInk.teal)
                    }
                }
            }
        }
    }

    private func conditionRow(_ machine: PlantMachine) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            PlantReading(machine.rawValue, value: "\(station.workshop.condition(machine))%")
            Text("Available performance \(Int((station.workshop.performance(of: machine) * 100).rounded()))% · \(station.workshop.suggestedJob(for: machine).rawValue)")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }
}

private struct PlantJobEditor: View {
    @Binding var station: PlantStation
    let voyage: WakeVoyage
    let machine: PlantMachine
    @State private var due: Int
    @State private var priority: Int
    @State private var scope: PlantWorkScope
    @State private var notice: String?

    init(station: Binding<PlantStation>, voyage: WakeVoyage, machine: PlantMachine) {
        _station = station
        self.voyage = voyage
        self.machine = machine
        let current = station.wrappedValue.workshop.queueOrder(machine: machine)
        _due = State(initialValue: max(voyage.day, current?.due ?? voyage.day))
        _priority = State(initialValue: current?.priority ?? 2)
        _scope = State(initialValue: current?.scope ?? station.wrappedValue.workshop.suggestedJob(for: machine))
    }

    var body: some View {
        let active = station.workshop.queueOrder(machine: machine)
        let proposal = active ?? PlantOrder(machine: machine, scope: scope, due: due, priority: priority, remaining: scope.hours)
        List {
            Section("Work order") {
                if active == nil {
                    Picker("Work scope", selection: $scope) { ForEach(PlantWorkScope.allCases) { Text($0.rawValue).tag($0) } }
                } else { PlantReading("Work scope", value: proposal.scope.rawValue) }
                Stepper("Earliest day · \(due)", value: $due, in: voyage.day...voyage.days)
                Stepper("Priority · \(priority) of 3", value: $priority, in: 1...3)
                Text("Higher priority is served first. Equal priorities are sorted by earliest work date.")
                    .font(.footnote).foregroundStyle(WakeInk.muted)
            }
            serviceSheet(proposal)
            Section {
                Button(active == nil ? "Queue work in draft" : "Update work order") { stage(existing: active != nil) }
                    .disabled(active?.priority == priority && active?.due == due)
                if let active, !active.started {
                    Button("Withdraw work order", role: .destructive) {
                        if station.workshop.cancel(machine) { notice = "Order removed from the draft." }
                    }
                }
            }
            if let notice { Text(notice).font(.callout) }
        }.plantDeskStyle(machine.rawValue)
    }

    private func serviceSheet(_ order: PlantOrder) -> some View {
        let deficits = station.workshop.missingParts(for: order)
        return Section("Service sheet") {
            PlantReading("Condition after completion", value: "\(max(station.workshop.condition(machine), order.scope.restore(station.workshop.condition(machine))))%")
            PlantReading("Progress", value: "\(Int(order.progress() * 100))% · \(order.remaining) h left")
            ForEach(PlantPart.allCases.filter { order.scope.parts(for: machine)[$0] != nil }) { part in
                let needed = order.scope.parts(for: machine)[part] ?? 0
                let shortage = deficits[part] ?? 0
                PlantReading(part.rawValue, value: order.started ? "Issued" : "\(needed) needed · \(shortage) short")
            }
        }
    }

    private func stage(existing: Bool) {
        let changed = existing ? station.workshop.revise(machine, due: due, priority: priority, voyage: voyage)
            : station.workshop.schedule(machine, scope: scope, due: due, priority: priority, voyage: voyage)
        notice = changed ? "Work queue updated in the engineering draft." : "This order changed. Review the current work queue."
    }
}

private struct PlantStoresDesk: View {
    @Binding var station: PlantStation
    let voyage: WakeVoyage

    var body: some View {
        let context = PlantConditions(voyage)
        List {
            Section("Port requisition") {
                ForEach(PlantPart.allCases) { part in partLine(part) }
                Button("Order missing parts for queue") { station.workshop.provisionQueue() }
            }
            Section("Delivery") {
                PlantReading(context.alongside ? "This port delivery" : "Current watch delivery", value: PlantFormat.cash(station.workshop.purchaseCost(at: context)))
                let count = station.workshop.requisition.values.reduce(0, +)
                PlantReading("Items on requisition", value: String(count))
                Text("Up to three of each part per call. Orders received at watch close become available to technicians on the next watch.")
                    .font(.footnote).foregroundStyle(WakeInk.muted)
            }
        }.plantDeskStyle("Spares & requisitions")
    }

    private func partLine(_ part: PlantPart) -> some View {
        let stock = station.workshop.stock[part] ?? 0
        let request = Binding<Int>(get: { station.workshop.requisition[part] ?? 0 }, set: { _ = station.workshop.request(part, quantity: $0) })
        return VStack(alignment: .leading, spacing: 5) {
            Stepper("\(part.rawValue) · order \(request.wrappedValue)", value: request, in: 0...min(3, 12 - stock))
            Text("\(stock) in stores · \(PlantFormat.cash(part.rate)) per item").font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }
}
