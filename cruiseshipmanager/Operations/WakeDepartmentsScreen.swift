import SwiftUI

struct WakeDepartmentsScreen: View {
    @EnvironmentObject private var ledger: WakeLedgerStore

    var body: some View {
        let voyage = ledger.active
        WakePaperScroll {
            WakeWorkingHeader(mark: "Service plan  /  Day \(voyage.day)", title: "Departments", detail: voyage.isComplete ? "Final assignments for \(voyage.name)." : "Set crew coverage and daily spending for \(voyage.name).")
            NavigationLink(value: WakeInstrumentRoute.projection) {
                HStack {
                    Label("Reserve projection", systemImage: "chart.xyaxis.line").font(.headline)
                    Spacer()
                    Image(systemName: "arrow.right")
                }
                .foregroundStyle(WakeInk.teal)
                .padding(.horizontal, 15).frame(minHeight: 48)
                .background(WakeInk.tint, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("departments.projection")
            capacityStrip(voyage)
            VStack(alignment: .leading, spacing: 11) {
                WakeFolioMark(title: "Department manifest")
                WakeRuledPanel {
                    ForEach(WakeDepartment.allCases) { department in
                        NavigationLink {
                            WakeDepartmentEditor(department: department)
                        } label: {
                            departmentRow(department, voyage: voyage)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("manifest.\(department.rawValue)")
                        if department != WakeDepartment.allCases.last {
                            Rectangle().fill(WakeInk.line).frame(height: 1).padding(.leading, 70)
                        }
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .registerWatchInstruments()
    }

    private func capacityStrip(_ voyage: WakeVoyage) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            WakeAdaptivePair {
                capacityRail("Crew in service", value: voyage.allocatedCrew, cap: voyage.crewCapacity, money: false)
            } second: {
                capacityRail("Planned per day", value: voyage.plannedSpend, cap: voyage.dailyBudgetLimit, money: true)
            }
        }
        .padding(18)
        .background(WakeInk.surface, in: RoundedRectangle(cornerRadius: WakeInk.corner))
    }

    private func capacityRail(_ label: String, value: Int, cap: Int, money: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            WakeLedgerPair(title: label, value: money ? WakeWorkingFormat.dollars(value) : "\(value) crew")
            GeometryReader { frame in
                Capsule().fill(WakeInk.line)
                    .overlay(alignment: .leading) {
                        Capsule().fill(WakeInk.teal)
                            .frame(width: frame.size.width * min(1, CGFloat(value) / CGFloat(max(1, cap))))
                    }
            }
            .frame(height: 3)
            .accessibilityHidden(true)
            Text("of \(money ? WakeWorkingFormat.dollars(cap) : String(cap)) available")
                .font(.caption)
                .foregroundStyle(WakeInk.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func departmentRow(_ department: WakeDepartment, voyage: WakeVoyage) -> some View {
        let plan = voyage.allocation(for: department)
        return HStack(spacing: 12) {
            WakeDepartmentStamp(department: department)
            VStack(alignment: .leading, spacing: 5) {
                Text(department.title)
                    .font(.headline)
                    .foregroundStyle(WakeInk.navy)
                Text("\(plan.crew) crew  ·  \(WakeWorkingFormat.dollars(plan.budget)) / day")
                    .font(.subheadline)
                    .foregroundStyle(WakeInk.muted)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(WakeInk.orange)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct WakeDepartmentEditor: View {
    let department: WakeDepartment
    @EnvironmentObject private var ledger: WakeLedgerStore

    var body: some View {
        let voyage = ledger.active
        let allocation = voyage.allocation(for: department)
        WakeServiceWorksheet(department: department, startingCrew: allocation.crew, startingBudget: allocation.budget)
            .id(voyage.id)
    }
}

private struct WakeServiceWorksheet: View {
    let department: WakeDepartment
    let startingCrew: Int
    let startingBudget: Int
    @State private var crew: Int
    @State private var budget: Int
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var ledger: WakeLedgerStore

    init(department: WakeDepartment, startingCrew: Int, startingBudget: Int) {
        self.department = department
        self.startingCrew = startingCrew
        self.startingBudget = startingBudget
        _crew = State(initialValue: startingCrew)
        _budget = State(initialValue: startingBudget)
    }

    private var crewLimit: Int {
        min(12, ledger.active.crewCapacity - ledger.active.allocatedCrew + startingCrew)
    }

    private var budgetLimit: Int {
        min(2_000, ledger.active.dailyBudgetLimit - ledger.active.plannedSpend + startingBudget)
    }

    var body: some View {
        let voyage = ledger.active
        WakePaperScroll {
            WakeWorkingHeader(mark: "Daily allocation  /  \(voyage.name)", title: department.title, detail: department.brief)
            VStack(alignment: .leading, spacing: 12) {
                WakeFolioMark(title: voyage.isComplete ? "Final allocation" : "Service worksheet")
                WakeRuledPanel {
                    allocationLine("Crew coverage", value: "\(crew) crew", guide: "Service target · \(voyage.serviceTarget(for: department).crew) crew", control: {
                        adjuster(title: "crew", lower: crew > 0, raise: crew < crewLimit, decrease: { crew -= 1 }, increase: { crew += 1 })
                    })
                    Rectangle().fill(WakeInk.line).frame(height: 1)
                    allocationLine("Daily allowance", value: WakeWorkingFormat.dollars(budget), guide: "Service target · \(WakeWorkingFormat.dollars(voyage.serviceTarget(for: department).budget))", control: {
                        adjuster(title: "allowance by $50", lower: budget >= 50, raise: budget + 50 <= budgetLimit, decrease: { budget -= 50 }, increase: { budget += 50 })
                    })
                }
            }
            if !voyage.isComplete {
                serviceProjection
                VStack(alignment: .leading, spacing: 10) {
                    WakeFolioMark(title: "Remaining after allocation")
                    WakeAdaptivePair {
                        WakeLedgerPair(title: "Unassigned crew", value: "\(voyage.crewCapacity - voyage.allocatedCrew + startingCrew - crew)")
                    } second: {
                        WakeLedgerPair(title: "Daily headroom", value: WakeWorkingFormat.dollars(voyage.dailyBudgetLimit - voyage.plannedSpend + startingBudget - budget))
                    }
                }
                if let error {
                    Text(error).font(.subheadline).foregroundStyle(WakeInk.orange)
                }
                Button {
                    if ledger.setAllocation(for: department, crew: crew, budget: budget) { dismiss() }
                    else { error = "This plan exceeds the available crew or daily budget. Adjust the allocation and try again." }
                } label: {
                    WakeSignedAction(text: "Save allocation", symbol: "checkmark")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("allocation.save")
                .disabled(!ledger.canAllocate(for: department, crew: crew, budget: budget))
            }
        }
        .navigationTitle("Department")
    }

    private var serviceProjection: some View {
        var proposed = ledger.active
        proposed.allocations[department] = WakeAllocation(crew: crew, budget: budget)
        let coverage = Int((proposed.coverage(for: department, target: proposed.serviceTarget(for: department)) * 100).rounded())
        return VStack(alignment: .leading, spacing: 6) {
            WakeFolioMark(title: "Service coverage")
            Text("\(coverage)% of target")
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .foregroundStyle(WakeInk.teal)
            Text("Coverage reflects posted crew, planned supplies and the reserve available to fund them.")
                .font(.footnote).foregroundStyle(WakeInk.muted)
        }
    }

    private func allocationLine<Control: View>(_ label: String, value: String, guide: String, @ViewBuilder control: () -> Control) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(label).font(.headline).foregroundStyle(WakeInk.navy)
            ViewThatFits(in: .horizontal) {
                HStack {
                    amountText(value)
                    Spacer(minLength: 12)
                    if !ledger.active.isComplete { control() }
                }
                VStack(alignment: .leading, spacing: 6) {
                    amountText(value)
                    if !ledger.active.isComplete { control() }
                }
            }
            Text(guide).font(.caption).foregroundStyle(WakeInk.muted)
        }
        .padding(17)
    }

    private func amountText(_ value: String) -> some View {
        Text(value)
            .font(.system(.title2, design: .rounded, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(WakeInk.orange)
            .fixedSize(horizontal: true, vertical: false)
    }

    private func adjuster(title: String, lower: Bool, raise: Bool, decrease: @escaping () -> Void, increase: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            stepButton("minus", name: "Decrease \(title)", enabled: lower, action: decrease)
            Rectangle().fill(WakeInk.line).frame(width: 1, height: 19)
            stepButton("plus", name: "Increase \(title)", enabled: raise, action: increase)
        }
        .background(WakeInk.paper, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(WakeInk.line).allowsHitTesting(false) }
        .fixedSize()
    }

    private func stepButton(_ symbol: String, name: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(enabled ? WakeInk.navy : WakeInk.muted.opacity(0.6))
                .frame(width: 45, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .disabled(!enabled)
    }
}
