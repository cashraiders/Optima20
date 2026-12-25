import SwiftUI

struct HarborCoverageDesk: View {
    private let voyage: WakeVoyage
    @ObservedObject var shelf: HarborShelfModel
    @State private var station: WakeDepartment = .cabins
    @State private var plan: HarborWatchInput
    @State private var comparison: String?
    @State private var attempt: UUID?
    @State private var busy = false

    init(voyage: WakeVoyage, shelf: HarborShelfModel) {
        self.voyage = voyage
        self.shelf = shelf
        _plan = State(initialValue: HarborWatchInput(voyage: voyage, station: .cabins))
    }

    var body: some View {
        Form {
            Section {
                Picker("Department", selection: $station) {
                    ForEach(WakeDepartment.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: station) { _, department in plan = .init(voyage: voyage, station: department) }
                Stepper("Crew assigned · \(plan.crew)", value: $plan.crew, in: 0...12)
                Stepper("Station allowance · $\(plan.allowance)", value: $plan.allowance, in: 0...2000, step: 50)
                Stepper("Total allowances · $\(plan.plannedTotal)", value: $plan.plannedTotal, in: 0...4000, step: 50)
                LabeledContent("Reserve", value: plan.reserve.formatted(.currency(code: "USD").precision(.fractionLength(0))))
            } header: {
                Text("Watch worksheet")
            } footer: {
                Text("Uses the watch’s current assignments against regular service targets. It excludes changes in demand for port turns and sea days. Worksheet edits stay on this screen.")
            }
            Section {
                if let ratio = plan.baseline {
                    LabeledContent("Onboard estimate", value: ratio.formatted(.percent.precision(.fractionLength(1))))
                        .accessibilityIdentifier("harbor.localEstimate")
                } else {
                    Text("The station allowance must fit inside the total allowances.")
                        .foregroundStyle(WakeInk.orange)
                }
                if !shelf.savedSite.isEmpty || ProcessInfo.processInfo.environment["WAKE_TEST_RUN"] == nil {
                    Button(busy ? "Checking…" : "Compare with service") { busy = true; comparison = nil; attempt = UUID() }
                        .disabled(busy || plan.baseline == nil)
                }
                if let comparison { Text(comparison).font(.subheadline).accessibilityIdentifier("harbor.comparison") }
            } header: {
                Text("Baseline coverage")
            } footer: {
                Text(shelf.savedSite.isEmpty && ProcessInfo.processInfo.environment["WAKE_TEST_RUN"] != nil
                     ? "Coverage combines crew and funded supplies before carryover strain. Connect a directory source to compare the onboard calculation with the service."
                     : "Compare sends only the department, crew, reserve and allowances to the directory service. The baseline excludes carryover strain.")
            }
        }
        .onChange(of: plan) { _, _ in attempt = nil; comparison = nil; busy = false }
        .scrollContentBackground(.hidden).background(WakeInk.paper).tint(WakeInk.orange)
        .navigationTitle("Coverage check")
        .task(id: attempt) {
            guard let request = attempt, let expected = plan.baseline else { return }
            defer { if attempt == request { busy = false } }
            do {
                let origin = try HarborServiceOrigin(address: shelf.savedSite.isEmpty ? HarborShelfModel.publishedOrigin : shelf.savedSite)
                let value = try await shelf.reader.verifyCoverage(plan, at: origin)
                try Task.checkCancellation()
                guard attempt == request else { return }
                let formatted = value.formatted(.percent.precision(.fractionLength(1)))
                comparison = abs(value - expected) <= 0.000000001
                    ? "The service confirms " + formatted + " coverage."
                    : "The service returned " + formatted + ". Its estimate differs from the onboard worksheet."
            } catch {
                if !Task.isCancelled, attempt == request {
                    comparison = (error as? HarborServiceIssue ?? .serverUnavailable).localizedDescription
                }
            }
        }
    }
}

struct HarborAvailabilityButton: View {
    @ObservedObject var shelf: HarborShelfModel
    @State private var token: UUID?
    @State private var busy = false
    @State private var message: String?
    var body: some View {
        Button(busy ? "Checking connection…" : "Check service status") { busy = true; message = nil; token = UUID() }
            .disabled(busy)
            .task(id: token) {
                guard token != nil else { return }
                defer { busy = false }
                do {
                    try await shelf.reader.checkAvailability(at: HarborServiceOrigin(address: shelf.savedSite))
                    message = "The calculation service is ready."
                } catch { if !Task.isCancelled { message = "The calculation service is unavailable. Onboard tools work offline." } }
            }
        if let message { Text(message).font(.footnote).foregroundStyle(WakeInk.muted) }
    }
}
