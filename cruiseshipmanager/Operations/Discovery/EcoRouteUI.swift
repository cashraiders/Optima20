import SwiftUI

struct EcoRoutePlanner: View {
    @Binding var station: EcoStation
    let voyage: WakeVoyage
    @State private var request = EcoRouteRequest()
    @State private var planner: EcoHaulage?
    @State private var choices: [EcoContract] = []
    @State private var current: EcoContract?
    @State private var running = true
    @State private var notice: String?

    var body: some View {
        List {
            criteria()
            if running { ProgressView("Calculating pier windows") }
            else if let planner, let current {
                if planner.windows().isEmpty {
                    Text("There are no remaining pier windows longer than 30 minutes. Review the shore berth and engine speed.")
                } else {
                    summary(planner, current)
                    ForEach(choices) { route in
                        contract(route, current: current, planner: planner)
                    }
                }
            }
        }.plantDeskStyle("Haulage planner").task(id: request) { await search(request) }
    }

    private func search(_ request: EcoRouteRequest) async {
        running = true
        let draft = station, baseline = voyage
        let task = Task.detached(priority: .userInitiated) {
            let calculator = EcoHaulage(draft, voyage: baseline)
            return (calculator, calculator.simulate(draft.order.freight), calculator.compare(request))
        }
        let snapshot = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
        guard !Task.isCancelled else { return }
        (planner, current, choices) = snapshot
        running = false
    }

    private func criteria() -> some View {
        Section("Through arrival") {
            Stepper("Up to \(request.limit) calls", value: $request.limit, in: 1...8)
            Toggle("Require final available pier", isOn: $request.finalCall)
            Picker("Tiebreak", selection: $request.goal) { ForEach(EcoGoal.allCases, id: \.self) { Text($0.rawValue) } }
            Text("Ranks overflow days first and remaining mass second. Keeps the number of trucks and projected ship conditions fixed. Costs include all sustainability orders.").font(.footnote)
            if let notice { Text(notice).foregroundStyle(WakeInk.teal) }
        }
    }

    private func summary(_ planner: EcoHaulage, _ baseline: EcoContract) -> some View {
        let count = planner.calendars(limit: request.limit, requireLast: request.finalCall).count * EcoVendor.allCases.count
        return Section("\(count) candidate timetables") {
            PlantReading("Current projection", value: "$\(baseline.invoice())")
            PlantReading("Overflow days", value: "\(baseline.breaches())")
            PlantReading("Arrival stock", value: "\(baseline.remaining()) kg")
        }
    }

    private func contract(_ plan: EcoContract, current: EcoContract, planner: EcoHaulage) -> some View {
        Section(plan.terms.vendor.rawValue) {
            Text(plan.daysText()).font(.headline)
            PlantReading("Bill / truck use", value: "$\(plan.invoice()) / \(plan.loadFactor())%")
            PlantReading("Peak / left", value: "\(plan.peak()) L / \(plan.remaining()) kg")
            PlantReading("Recovered / waste", value: "\(plan.recovered()) / \(plan.disposed()) kg")
            PlantReading("Carbon", value: "\(plan.emissions()) pt")
            Text(plan.difference(current)).foregroundStyle(WakeInk.teal)
            contingency(plan, planner: planner)
            Button("Apply schedule") {
                station.order.freight = plan.terms
                notice = "\(plan.terms.vendor.rawValue) · \(plan.daysText())"
                self.current = plan
            }.disabled(station.order.freight == plan.terms)
        }
    }

    @ViewBuilder private func contingency(_ plan: EcoContract, planner: EcoHaulage) -> some View {
        if let disrupted = planner.disruption(plan) {
            DisclosureGroup("Miss the largest pickup") {
                Text(plan.risk(disrupted))
                if let next = planner.spareWindow(plan) { Text("Next spare pier · day \(next)") }
                else { Text("No spare pier after this call.") }
            }
        }
    }
}
