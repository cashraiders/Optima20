import SwiftUI

struct CharterCalendarView: View {
    @Binding var calendar: WatchCalendar
    let voyage: WakeVoyage
    @State private var selection: WatchSelection = .every
    @State private var source: WatchTemplate = .fitting
    @State private var old: WatchCalendar?
    @State private var changed: [Int] = []

    var body: some View {
        List {
            bulk()
            Section {
                ForEach((voyage.day + 1)..<(voyage.days + 1), id: \.self) { day in
                    row(day)
                }
            } header: { Text("Schedule · $\(calendar.expenditure(voyage)) including today") }
            footer: { Text("A dated order replaces the department plan when the watch opens. Unscheduled dates inherit the last plan. Sign or save the charter to commit.") }
            ShareLink(item: calendar.report(voyage)) { Label("Share orders", systemImage: "square.and.arrow.up") }
        }.navigationTitle("Watch calendar")
    }

    private func bulk() -> some View {
        Section {
            Picker("Dates", selection: $selection) {
                ForEach(WatchSelection.allCases) { Text($0.rawValue) }
            }
            Picker("Allocation", selection: $source) {
                ForEach(WatchTemplate.choices(voyage)) { Text($0.rawValue) }
            }
            Button("Fill unlocked dates") { update { $0.fill(selection, with: source, voyage: voyage) } }
                .accessibilityIdentifier("calendar.fill")
            Button("Clear unlocked dates", role: .destructive) { update { $0.clear(selection, voyage: voyage) } }
            if let old {
                Text(changed.isEmpty ? "No dates changed." : "Updated · " + changed.map { "D\($0)" }.joined(separator: ", "))
                    .accessibilityIdentifier("calendar.changes")
                Button("Undo calendar edit") { calendar = old; self.old = nil; changed = [] }
            }
        }
    }

    private func row(_ day: Int) -> some View {
        let order = calendar.order(day)
        return NavigationLink {
            WatchOrderEditor(day: day, voyage: voyage, calendar: calendar) { updated in
                update { $0 = updated }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Day \(day) · \(voyage.isPortCall(day: day) ? "Port" : "At sea")").font(.headline)
                    Text(order?.summary() ?? "Carry prior plan forward").font(.subheadline)
                    if let order {
                        let level = order.lowestCoverage(in: voyage)
                        Text("Lowest before strain · \(level.0.title) \(level.1)%").font(.caption).foregroundStyle(WakeInk.muted)
                    }
                }
                if order?.pinned == true { Spacer(); Image(systemName: "lock").foregroundStyle(WakeInk.teal) }
            }
        }.accessibilityIdentifier("calendar.day.\(day)")
    }

    private func update(_ change: (inout WatchCalendar) -> Void) {
        var next = calendar
        change(&next)
        old = calendar
        changed = next.changeDays(from: calendar, voyage: voyage)
        calendar = next
    }
}

private struct WatchOrderEditor: View {
    let day: Int
    let voyage: WakeVoyage
    @State var calendar: WatchCalendar
    let save: (WatchCalendar) -> Void
    @State private var donor: WakeDepartment = .cabins
    @State private var recipient: WakeDepartment = .dining
    @State private var scope: WatchSelection = .every
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let current = calendar.order(day) ?? WatchOrder(day: day, source: .fixed,
                                                      plan: calendar.inherited(day: day, voyage: voyage), revised: true)
        Form {
            choices(current)
            Section(current.summary()) {
                ForEach(WakeDepartment.allCases) { department in controls(current, station: department) }
            }.disabled(current.pinned)
            transfer(current)
            if day < voyage.days && calendar.order(day) != nil { copying() }
        }
        .navigationTitle("Day \(day)")
        .toolbar {
            Button("Use draft") { save(calendar); dismiss() }.accessibilityIdentifier("calendar.accept")
        }
    }

    private func choices(_ current: WatchOrder) -> some View {
        Section {
            Menu("Load template") {
                ForEach(WatchTemplate.choices(voyage)) { pattern in
                    Button(pattern.rawValue) {
                        if let entry = calendar.makeOrder(pattern, day, voyage) { calendar.set(entry) }
                    }
                }
            }.disabled(current.pinned)
            if calendar.order(day) != nil {
                Button(current.pinned ? "Unlock date" : "Lock date") { calendar.flipLock(day) }.accessibilityIdentifier("calendar.lock")
                Button("Inherit prior plan", role: .destructive) { calendar.drop(day) }.disabled(current.pinned)
            } else {
                Button("Freeze inherited plan") { calendar.set(current) }
            }
        } footer: { Text("Locked dates survive bulk edits and strategy changes.") }
    }

    private func controls(_ entry: WatchOrder, station: WakeDepartment) -> some View {
        let plan = entry.plan[station] ?? station.openingAllocation
        let people = min(12, 28 - entry.crew() + plan.crew)
        let budget = min(2_000, 4_000 - entry.cost() + plan.budget)
        return DisclosureGroup("\(station.title) · \(plan.crew) crew · $\(plan.budget)") {
            Stepper("Crew · \(plan.crew)", value: Binding(get: { plan.crew }, set: { value in
                if let new = entry.adding(station, crew: value - plan.crew, money: 0) { calendar.set(new) }
            }), in: 0...people)
            Stepper("Budget · $\(plan.budget)", value: Binding(get: { plan.budget }, set: { value in
                if let new = entry.adding(station, crew: 0, money: value - plan.budget) { calendar.set(new) }
            }), in: 0...budget, step: 50)
        }
    }

    private func transfer(_ order: WatchOrder) -> some View {
        let swap = order.moving(from: donor, to: recipient, crew: 1, budget: 50)
        return Section("Shift resources") {
            Picker("From", selection: $donor) { ForEach(WakeDepartment.allCases) { Text($0.title).tag($0) } }
            Picker("To", selection: $recipient) { ForEach(WakeDepartment.allCases) { Text($0.title).tag($0) } }
            Button("Transfer 1 crew and $50") { if let swap { calendar.set(swap) } }
                .disabled(swap == nil).accessibilityIdentifier("calendar.transfer")
        }.disabled(order.pinned)
    }

    private func copying() -> some View {
        Section("Copy to later dates") {
            Picker("Repeat", selection: $scope) { ForEach(WatchSelection.allCases) { Text($0.rawValue) } }
            Button("Copy to unlocked dates") { calendar.repeatPlan(day, selection: scope, voyage: voyage) }
        }
    }
}

