import SwiftUI

struct BundleBuilder: View {
    @EnvironmentObject private var ledger: WakeLedgerStore
    @Environment(\.dismiss) private var dismiss
    @State private var bundle: ServiceBundle
    @State private var objective = BundleObjective.impact
    @State private var recommendation: BundleQuote?
    @State private var searching = false
    @State private var error: String?
    @State private var confirm = false

    init(voyage: WakeVoyage) {
        _bundle = State(initialValue: ServiceBundle(voyage))
    }

    var body: some View {
        let quote = bundle.today()
        List {
            overview(quote)
            collections()
            planner()
            ForEach(DeskDivision.allCases) { group in division(group, quote: quote) }
        }
        .navigationTitle("Service bundle")
        .safeAreaInset(edge: .bottom) { footer(quote) }
        .onChange(of: bundle) { _, _ in recommendation = nil }
        .onChange(of: objective) { _, _ in recommendation = nil }
        .confirmationDialog("Run these desks every watch through arrival?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Post \(bundle.selected.count) orders") { post() }.accessibilityIdentifier("bundle.post")
        } message: { Text(quote.orderNames().joined(separator: ", ") + ". Undo as a group before responding or closing.") }
        .alert("Orders not saved", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func overview(_ quote: BundleQuote) -> some View {
        Section {
            Text("Choose extra services").font(WakeInk.headline)
            Text("New desks start with standard orders. Existing orders stay in place. Check the combined cost before posting.")
                .font(.subheadline)
            Stepper("Desk cap · $\(bundle.dailyLimit)", value: $bundle.dailyLimit, in: 0...2200, step: 50)
                .accessibilityIdentifier("bundle.budget")
            Toggle("Cover all four divisions", isOn: $bundle.includeAllDivisions)
            NavigationLink { BundleProjection(bundle: bundle) } label: {
                Label("Check through arrival", systemImage: "calendar.badge.clock")
            }.accessibilityIdentifier("bundle.outlook")
        } footer: {
            Text("The cap covers all extra desks today. Future days can cost more. Only this bundle uses the cap.")
        }
    }

    private func collections() -> some View {
        Section("Replace unlocked picks") {
            ForEach(ServiceCollection.allCases) { group in
                Button { bundle.select(group) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(group.rawValue).font(.headline)
                        Text(group.description(posted: bundle.posted)).font(.footnote).foregroundStyle(WakeInk.muted)
                    }
                }.accessibilityIdentifier("bundle." + group.rawValue)
                    .disabled(group.additions(to: bundle.posted).isEmpty)
            }
            Button("Clear picks and pins") { bundle.reset() }.disabled(bundle.selected.isEmpty)
        }
    }

    private func planner() -> some View {
        Section {
            Picker("Favor", selection: $objective) {
                ForEach(BundleObjective.allCases, id: \.self) { Text($0.rawValue) }
            }
            if !bundle.required.isEmpty {
                Text("Keep · " + bundle.lockedNames().joined(separator: ", ")).font(.footnote)
            }
            Button("Suggest a bundle") { Task { await suggest() } }
                .disabled(searching).accessibilityIdentifier("bundle.suggest")
            if searching { ProgressView("Pricing combinations") }
            if let offer = recommendation {
                if let reason = offer.blockReason() {
                    Text("No match in this search. " + reason)
                } else {
                    Text(offer.orderNames().joined(separator: " · ")).font(.subheadline)
                    Text(offer.summary()).font(.footnote).foregroundStyle(WakeInk.teal)
                    Button("Use suggestion") { bundle = offer.bundle }.disabled(bundle == offer.bundle)
                        .accessibilityIdentifier("bundle.use")
                }
            }
        } header: { Text("Build from pinned desks") }
        footer: { Text("The planner adds one desk at a time, then tries swaps. Pin any essentials below. Results are suggestions for today.") }
    }

    private func suggest() async {
        let model = BundleSearch(draft: bundle, objective: objective)
        searching = true
        let result = await Task.detached(priority: .userInitiated) { model.suggest() }.value
        if model.draft == bundle && model.objective == objective { recommendation = result }
        searching = false
    }

    private func division(_ group: DeskDivision, quote: BundleQuote) -> some View {
        Section(group.rawValue) {
            Button("Toggle available desks") { bundle.chooseDivision(group) }
                .disabled(!group.offices.contains { !bundle.posted.contains($0) && !bundle.required.contains($0) })
            ForEach(group.offices) { desk in officeRow(desk, quote) }
        }
    }

    private func officeRow(_ office: ShipOffice, _ quote: BundleQuote) -> some View {
        let picked = quote.line(office)
        let pinned = bundle.required.contains(office)
        return HStack {
            Button { bundle.toggle(office) } label: {
                Label(office.rawValue, systemImage: picked == nil ? "circle" : "checkmark.circle.fill")
            }.disabled(bundle.posted.contains(office) || pinned)
            Spacer()
            if let picked { Text("$\(picked.quote.cost)").monospacedDigit() }
            if bundle.posted.contains(office) { Text("Posted").font(.caption) }
            else {
                Button { bundle.require(office) } label: {
                    Image(systemName: pinned ? "pin.fill" : "pin").frame(minWidth: 42, minHeight: 44)
                }.accessibilityLabel((pinned ? "Unpin " : "Pin ") + office.rawValue)
            }
        }.buttonStyle(.borderless)
    }

    private func footer(_ quote: BundleQuote) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(quote.summary()).font(.subheadline.weight(.semibold))
            if let reason = quote.blockReason() { Text(reason).foregroundStyle(WakeInk.muted).font(.caption) }
            Button { confirm = true } label: {
                Text("Review orders · $\(quote.estimate()) total").frame(maxWidth: .infinity, minHeight: 32)
            }.buttonStyle(.borderedProminent).tint(WakeInk.teal).foregroundStyle(WakeInk.onAccent)
                .disabled(quote.blockReason() != nil || ledger.busy)
                .accessibilityIdentifier("bundle.review")
        }.padding().background(WakeInk.surface)
    }

    private func post() {
        do { try ledger.postBundle(bundle); dismiss() }
        catch { self.error = ledger.storageNotice ?? error.localizedDescription }
    }
}

private struct BundleProjection: View {
    let bundle: ServiceBundle
    @State private var buffer = 0
    @State private var model: BundleOutlook?

    var body: some View {
        List {
            Stepper("Daily incidents · $\(buffer)", value: $buffer, in: 0...1_000, step: 50)
            if let model {
                results(model)
                dependencies(model.quote)
                ForEach(model.rows) { row in
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Day \(row.day) · $\(row.balance) left").font(.headline)
                        Text(row.reconciliation()).font(.caption)
                    }
                }
                ShareLink(item: model.report()) { Label("Share estimate", systemImage: "square.and.arrow.up") }
            } else { ProgressView("Forecasting through arrival") }
        }.navigationTitle("Bundle outlook")
            .task(id: buffer) { await update(buffer) }
    }

    private func update(_ fee: Int) async {
        let draft = bundle
        model = nil
        let task = Task.detached(priority: .userInitiated) { BundleOutlook(draft, buffer: fee) }
        let value = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
        if !Task.isCancelled { model = value }
    }

    private func results(_ model: BundleOutlook) -> some View {
        Section("Desk fees · $\(model.totalFees())") {
            if let day = model.mostExpensiveDay() {
                Text("Peak · Day \(day.day) · $\(day.desk.extra)")
            }
            if let first = model.firstUnfunded() {
                Text("First funding gap · Day \(first)").foregroundStyle(WakeInk.orange)
            }
            if let top = model.quote.topContributor() {
                Text("Best new mood effect today · \(top.id.rawValue) · +\(top.effect)")
            }
        }
    }

    @ViewBuilder private func dependencies(_ quote: BundleQuote) -> some View {
        let adjusted = quote.shiftedOrders()
        if !adjusted.isEmpty {
            Section("Effect on existing orders") {
                ForEach(adjusted) { item in
                    Text("\(item.id.rawValue) · $\(item.paid) · \(WakeWorkingFormat.signedMood(item.effect))")
                }
            }
        }
    }
}

