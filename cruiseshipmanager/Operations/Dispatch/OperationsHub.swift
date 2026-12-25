import SwiftUI

struct OperationsHub: View {
    @EnvironmentObject private var ledger: WakeLedgerStore
    @State private var showBundle = false
    @State private var showCharter = false
    @Environment(\.dynamicTypeSize) private var size
    @State private var division: DeskDivision?
    @State private var selected: ShipOffice?
    @State private var receipt: String?

    var body: some View {
        let voyage = ledger.active
        let sheet = voyage.forecast
        WakePaperScroll {
            WakeWorkingHeader(mark: "Dispatch  /  Day \(voyage.day)", title: "Ship operations",
                              detail: voyage.isComplete ? "Review final watch expenses and guest effects." : "Open a desk to try a plan. Post it to run that service every day from this watch onward.")
            if !voyage.isComplete {
                totals(sheet)
                if let receipt { Text(receipt).foregroundStyle(WakeInk.teal).accessibilityIdentifier("dispatch.receipt") }
                if ledger.canWithdrawOrders || ledger.canRepostOrders { revisions() }
                actions(voyage, activeCount: sheet.offices.lines.count)
                ForEach(DeskDivision.allCases.filter { division == nil || $0 == division }) { section in
                    deskGroup(section, bill: sheet.offices)
                }
                policy()
            }
            if voyage.isComplete {
                charterLink()
            }
            if let reports = voyage.dispatchLog {
                NavigationLink { StationAccounts(history: reports, voyage: voyage) } label: {
                    WakeSignedAction(text: "Operations ledger", symbol: "book.pages")
                }.buttonStyle(.plain).accessibilityIdentifier("dispatch.ledger")
            } else if voyage.isComplete {
                Text("No extra services were posted for this voyage. Open Logbook for the department reports.")
            }
        }
        .navigationTitle("Operations")
        .navigationDestination(isPresented: $showCharter) { CharterBoard() }
        .sheet(isPresented: $showBundle) {
            NavigationStack {
                BundleBuilder(voyage: voyage)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showBundle = false }
                        }
                    }
            }
        }
        .sheet(item: $selected) { office in
            editor(office, voyage: voyage)
                .presentationDetents([.large])
        }
    }

    private func charterLink() -> some View {
        Button { showCharter = true } label: {
            Label("Captain’s charter", systemImage: "flag.checkered")
        }.accessibilityIdentifier("dispatch.charter")
    }

    private func actions(_ voyage: WakeVoyage, activeCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            NavigationLink { DispatchOutlook(voyage: voyage) } label: {
                WakeSignedAction(text: "Rehearse remaining days", symbol: "chart.xyaxis.line", fill: WakeInk.teal)
            }.buttonStyle(.plain).accessibilityIdentifier("dispatch.outlook")
            Button { showBundle = true } label: {
                Label("Post a service bundle", systemImage: "square.stack.3d.up").frame(maxWidth: .infinity, minHeight: 44)
            }.disabled(activeCount == ShipOffice.allCases.count)
                .accessibilityIdentifier("dispatch.bundle")
            let layout = size >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                charterLink()
                if size < .xxLarge { Spacer(minLength: 0) }
                divisionMenu()
            }.font(.subheadline.weight(.semibold))
        }
    }

    private func divisionMenu() -> some View {
        Menu {
            Picker("Division", selection: $division) {
                Text("All desks").tag(DeskDivision?.none)
                ForEach(DeskDivision.allCases) { group in Text(group.rawValue).tag(Optional(group)) }
            }
        } label: {
            Label(division?.rawValue ?? "All desks", systemImage: "line.3.horizontal.decrease.circle")
        }.accessibilityIdentifier("dispatch.filter")
    }

    private func deskGroup(_ section: DeskDivision, bill: OfficeDay) -> some View {
        let entries = bill.lines.filter { $0.office.division == section }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                WakeFolioMark(title: section.rawValue)
                Spacer()
                Text("$\(entries.reduce(0) { $0 + $1.paid })").font(WakeInk.instrument)
            }
            WakeRuledPanel {
                ForEach(section.offices) { office in
                    desk(office, report: entries.first { $0.office == office })
                    if office != section.offices.last { Divider().padding(.leading, 50) }
                }
            }
        }
    }

    private func totals(_ forecast: WakeWatchForecast) -> some View {
        let bill = forecast.offices
        return VStack(alignment: .leading, spacing: 12) {
            WakeAdaptivePair {
                WakeLedgerPair(title: "Full watch", value: WakeWorkingFormat.dollars(forecast.charge))
            } second: {
                WakeLedgerPair(title: "Closing mood", value: "\(forecast.moodAfterClose)%")
            }
            Text("$\(bill.service) departments + $\(bill.extra) extra services").font(.callout.monospacedDigit())
                .accessibilityIdentifier("dispatch.total")
            if bill.shortfall > 0 {
                Label("$\(bill.shortfall) short. Unfunded desks lose goodwill.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(WakeInk.orange)
            }
            Text("\(bill.lines.count) of \(ShipOffice.allCases.count) desks posted").font(.subheadline.bold()).foregroundStyle(WakeInk.teal)
                .accessibilityIdentifier("dispatch.count")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(WakeInk.surface, in: RoundedRectangle(cornerRadius: WakeInk.corner))
    }

    private func desk(_ office: ShipOffice, report: OfficeReceipt?) -> some View {
        Button { selected = office } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: office.symbol).font(.title3).foregroundStyle(WakeInk.orange).frame(width: 26)
                VStack(alignment: .leading, spacing: 5) {
                    Text(office.rawValue).font(.headline)
                    if let report {
                        Text("$\(report.paid) · \(WakeWorkingFormat.signedMood(report.effect))").font(WakeInk.instrument).foregroundStyle(WakeInk.teal)
                        Text(report.quote.summary).font(.footnote).foregroundStyle(WakeInk.muted)
                    } else { Text(office.brief).font(.subheadline).foregroundStyle(WakeInk.muted) }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(WakeInk.muted)
            }
            .padding(16).contentShape(Rectangle()).multilineTextAlignment(.leading)
        }.buttonStyle(.plain).accessibilityIdentifier("desk." + office.rawValue)
    }

    private func revisions() -> some View {
        HStack {
            if ledger.canWithdrawOrders {
                Button { revise(false) } label: { Label("Undo order", systemImage: "arrow.uturn.backward").frame(minHeight: 44) }
                    .accessibilityIdentifier("dispatch.undo")
            }
            Spacer()
            if ledger.canRepostOrders {
                Button { revise(true) } label: { Label("Redo order", systemImage: "arrow.uturn.forward").frame(minHeight: 44) }
                    .accessibilityIdentifier("dispatch.redo")
            }
        }
    }

    private func revise(_ redo: Bool) {
        do {
            try ledger.reviseOrders(redo: redo)
            receipt = redo ? "Order reposted." : "Restored the previous orders."
        } catch { receipt = error.localizedDescription }
    }

    private func policy() -> some View {
        VStack(alignment: .leading, spacing: 7) {
            WakeFolioMark(title: "How settlement works")
            Text("Each desk adds up to $180 beyond the $4,000 department limit. You can revise a plan before closing. Undo and redo retain the last 16 orders until you close, respond to an incident or leave the voyage.")
            Text("At close, departments draw first. Remaining funds are split proportionally. An underfunded desk still runs, loses positive mood credit and incurs an extra one-point penalty.")
        }.font(.footnote).foregroundStyle(WakeInk.muted)
    }

    @ViewBuilder private func editor(_ office: ShipOffice, voyage: WakeVoyage) -> some View {
        switch office {
        case .shore: OrderDraft(office, voyage, \.shore, notice: $receipt) { ShoreConsole(station: $0, voyage: voyage) }
        case .roster: OrderDraft(office, voyage, \.roster, notice: $receipt) { RosterConsole(station: $0, voyage: voyage) }
        case .plant: OrderDraft(office, voyage, \.plant, notice: $receipt) { PlantConsole(station: $0, voyage: voyage) }
        case .hotel: OrderDraft(office, voyage, \.hotel, notice: $receipt) { HotelConsole(station: $0, voyage: voyage) }
        case .stage: OrderDraft(office, voyage, \.stage, notice: $receipt) { StageConsole(station: $0, voyage: voyage) }
        case .club: OrderDraft(office, voyage, \.club, notice: $receipt) { ClubConsole(station: $0, voyage: voyage) }
        case .press: OrderDraft(office, voyage, \.press, notice: $receipt) { PressConsole(station: $0, voyage: voyage) }
        case .eco: OrderDraft(office, voyage, \.eco, notice: $receipt) { EcoConsole(station: $0, voyage: voyage) }
        case .survey: OrderDraft(office, voyage, \.survey, notice: $receipt) { SurveyConsole(station: $0, voyage: voyage) }
        case .market: OrderDraft(office, voyage, \.market, notice: $receipt) { MarketConsole(station: $0, voyage: voyage) }
        case .freight: OrderDraft(office, voyage, \.freight, notice: $receipt) { FreightConsole(station: $0, voyage: voyage) }
        case .galley: OrderDraft(office, voyage, \.galley, notice: $receipt) { GalleyConsole(station: $0, voyage: voyage) }
        }
    }
}

private struct OrderDraft<P: StationProgram, Content: View>: View {
    @EnvironmentObject private var ledger: WakeLedgerStore
    @Environment(\.dismiss) private var dismiss
    let office: ShipOffice
    let baseline: WakeVoyage
    let slot: WritableKeyPath<WakeVoyage, P?>
    let content: (Binding<P>) -> Content
    @State private var draft: P
    @State private var error: String?
    @State private var discard = false
    @Binding private var notice: String?
    private let initial: P

    init(_ office: ShipOffice, _ voyage: WakeVoyage, _ slot: WritableKeyPath<WakeVoyage,P?>,
         notice: Binding<String?>, @ViewBuilder content: @escaping (Binding<P>) -> Content) {
        self.office = office
        baseline = voyage
        self.slot = slot
        self.content = content
        initial = voyage[keyPath: slot] ?? P.initial(voyage)
        _draft = State(initialValue: initial)
        _notice = notice
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                content($draft).frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                footer.fixedSize(horizontal: false, vertical: true)
            }
            .navigationTitle(office.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { cancel() }.accessibilityIdentifier("order.cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Post") { post() }.accessibilityIdentifier("order.post")
                        .disabled(ledger.busy || baseline[keyPath: slot] == draft)
                }
            }
        }
        .interactiveDismissDisabled(draft != initial)
        .alert("Discard changes?", isPresented: $discard) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
        .alert("Order not saved", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private var preview: OfficeDay {
        // A berth or cabin order can change another desk's fuel or breakfast demand.
        var proposed = baseline
        proposed[keyPath: slot] = draft
        return proposed.settlement()
    }

    @ViewBuilder private var footer: some View {
        let bill = preview
        if let item = bill.lines.first(where: { $0.office == office }) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Draft · $\(item.quote.cost) today · \(WakeWorkingFormat.signedMood(item.effect))")
                    .font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(WakeInk.teal)
                Text(bill.shortfall > 0 ? "$\(bill.shortfall) short across desks. This desk receives $\(item.paid)." : "Post to run at close. You can revise this order.")
                    .font(.caption).foregroundStyle(WakeInk.muted)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(WakeInk.surface)
        }
    }

    private func cancel() {
        if initial == draft { dismiss() } else { discard = true }
    }

    private func post() {
        do {
            try ledger.postStation(draft, at: slot, basedOn: baseline)
            notice = "\(office.rawValue) posted for day \(baseline.day)."
            dismiss()
        } catch { self.error = ledger.storageNotice ?? error.localizedDescription }
    }
}
