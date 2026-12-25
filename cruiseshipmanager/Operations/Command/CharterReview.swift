import SwiftUI

struct CharterDayView: View {
    let grade: CharterGrade
    let terms: CharterTerms

    var body: some View {
        List {
            Section("\(grade.earned()) of \(terms.totalWeight()) points") {
                ForEach(grade.flags) { flag in
                    VStack(alignment: .leading, spacing: 7) {
                        Label(flag.metric.rawValue, systemImage: flag.passed ? "checkmark.circle.fill" : "minus.circle")
                            .foregroundStyle(flag.passed ? WakeInk.teal : WakeInk.orange)
                        Text(flag.reading()).monospacedDigit()
                        Text(flag.metric.definition(flagship: terms.flagship)).font(.footnote).foregroundStyle(WakeInk.muted)
                    }
                }
            }
            close(grade.watch)
            if !grade.perfect {
                Section("Review priorities") {
                    ForEach(grade.priorities(terms: terms), id: \.self) { Text($0) }
                }
            }
        }.navigationTitle("Day \(grade.id) · \(grade.percentage())%")
    }

    private func close(_ day: CharterWatch) -> some View {
        Section("At handover") {
            ForEach(WakeDepartment.allCases) { desk in
                LabeledContent(desk.title, value: "\(day.coverage[desk, default: 0])% · \(day.strain[desk, default: 0]) strain")
            }
            LabeledContent("Mood", value: "\(day.mood)%")
            LabeledContent("Spent", value: "$\(day.totalSpend())")
            LabeledContent("Reserve", value: "$\(day.reserve)")
            let gaps = day.missingDivisions()
            if !gaps.isEmpty {
                Text("No fully funded desks · " + gaps.map(\.rawValue).joined(separator: ", ")).font(.footnote)
            }
        }
    }
}

struct CharterReview: View {
    let score: CharterScore
    @State private var failures = false
    @State private var metric: CharterMetric?

    var body: some View {
        let data = CharterDebrief(grades: score.grades)
        List {
            records(data)
            objectives(data)
            spending(data)
            staffing(data)
            effects(data)
        }.navigationTitle("Performance review")
    }

    private func records(_ data: CharterDebrief) -> some View {
        Section("Watch reports") {
            Toggle("Missed goals only", isOn: $failures)
            if failures {
                Picker("Goal", selection: $metric) {
                    Text("Any miss").tag(CharterMetric?.none)
                    ForEach(score.terms.goals) { clause in Text(clause.metric.rawValue).tag(Optional(clause.metric)) }
                }
            }
            let rows = data.filter(metric: metric, failures: failures)
            if rows.isEmpty { Text("No missed goals in this selection.") }
            ForEach(rows) { day in
                NavigationLink("Day \(day.id) · \(day.earned()) pt") { CharterDayView(grade: day, terms: score.terms) }
            }
        }
    }

    private func objectives(_ data: CharterDebrief) -> some View {
        Section("Targets") {
            if let cost = score.mostExpensiveMiss() { Text("Most points lost · \(cost.rawValue)").foregroundStyle(WakeInk.orange) }
            ForEach(score.terms.goals) { goal in
                let metric = goal.metric
                DisclosureGroup("\(metric.rawValue) · \(score.successes(metric))/\(score.grades.count)") {
                    Text("Current streak · \(data.streak(metric))")
                    Text(data.trend(metric))
                    Text(data.curve(metric).map(metric.format).joined(separator: " → ")).font(.footnote)
                    if let worst = data.worstGap(metric) {
                        NavigationLink("Largest miss · Day \(worst.id)") { CharterDayView(grade: worst, terms: score.terms) }
                    }
                }
            }
        }
    }

    private func spending(_ data: CharterDebrief) -> some View {
        Section("Spending · $\(score.totalOutlay())") {
            if let first = score.firstShortfall() { Text("First shortfall · Day \(first)").foregroundStyle(WakeInk.orange) }
            ForEach(CharterExpense.allCases) { item in
                VStack(alignment: .leading) {
                    LabeledContent(item.rawValue, value: "$\(data.spending(item)) · \(data.share(item))%")
                    if let peak = data.peakExpense(item) {
                        Text("Peak · Day \(peak.day) · $\(item.amount(peak))").font(.caption).foregroundStyle(WakeInk.muted)
                    }
                }
            }
        }
    }

    private func staffing(_ data: CharterDebrief) -> some View {
        Section("Relief priority") {
            ForEach(data.reliefPriority()) { desk in
                LabeledContent(desk.title, value: "\(data.meanCoverage(desk))% · \(data.pressureDays(desk).count) strained days")
            }
        }
    }

    private func effects(_ data: CharterDebrief) -> some View {
        let desks = data.fundedOfficeRanking()
        return Section("Fully funded services") {
            if desks.isEmpty { Text("No fully funded service orders.") }
            ForEach(desks) { desk in
                let total = data.officeImpact(desk)
                LabeledContent(desk.rawValue, value: "\(total.days) days · \(WakeWorkingFormat.signedMood(total.net))")
            }
        }
    }
}

struct CharterTrialView: View {
    let draft: SailingCharter
    let voyage: WakeVoyage
    let apply: (WatchCalendar) -> Void
    @State private var priority: CoursePriority = .score
    @State private var policy: CharterPolicy = .free
    @State private var responsesOnly = false
    @State private var courses: [CharterTrial] = []
    @State private var spread: [CharterTrial] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let comparison = CharterComparison(voyage: voyage, draft: draft, policy: policy)
        let choices = responsesOnly ? spread : courses
        List {
            comparisonControls()
            if choices.isEmpty { ProgressView("Running the voyage") }
            ForEach(choices.sorted(by: priority.before)) { trial in
                result(trial, reference: choices.first)
            }
        }.navigationTitle("Compare outcomes")
            .task(id: comparison) { await update(comparison) }
    }

    private func comparisonControls() -> some View {
        Section {
            Toggle("Compare incident responses", isOn: $responsesOnly).accessibilityIdentifier("trial.responses")
            if !responsesOnly {
                Picker("Response", selection: $policy) {
                    ForEach(CharterPolicy.allCases) { Text($0.rawValue) }
                }
            }
            Picker("Rank by", selection: $priority) {
                ForEach(CoursePriority.allCases, id: \.self) { Text($0.rawValue) }
            }
        } footer: {
            Text("Forecasts replay likely incidents with your voyage seed. Value allows $60 per mood point. Responses stay hypothetical. Schedules start tomorrow and keep locked dates.")
        }
    }

    private func update(_ input: CharterComparison) async {
        courses = []
        spread = []
        let task = Task.detached(priority: .userInitiated) { (input.candidates(), input.policySpread()) }
        let rows = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
        guard !Task.isCancelled else { return }
        courses = rows.0
        spread = rows.1
    }

    private func result(_ trial: CharterTrial, reference: CharterTrial?) -> some View {
        Section {
            LabeledContent(responsesOnly ? trial.policy.rawValue : trial.course.rawValue, value: "\(trial.result.average())%")
                .font(.headline).accessibilityIdentifier("trial.result")
            Text("$\(trial.balance()) at arrival · \(trial.result.points()) pt · $\(trial.unfilled()) short")
                .font(.subheadline.monospacedDigit())
            if let reference, reference.id != trial.id {
                Text(trial.advantage(over: reference)).font(.footnote).foregroundStyle(WakeInk.teal)
            }
            NavigationLink("Watch by watch") { details(trial) }
            if !responsesOnly && trial.calendar != draft.calendar {
                Button("Use this schedule") { apply(trial.calendar); dismiss() }.accessibilityIdentifier("trial.apply")
            }
        }
    }

    private func details(_ trial: CharterTrial) -> some View {
        List {
            Section("Trial · \(trial.policy.rawValue)") {
                Text("$\(trial.incidentBill()) in simulated responses · \(trial.pointsPerDay()) pt/day")
                if let worst = trial.worstDay() {
                    Text("Lowest score · Day \(worst.id) · \(worst.earned()) pt")
                }
                ForEach(trial.taskList(), id: \.self) { Text($0).font(.footnote) }
            }
            ForEach(trial.remaining()) { day in
                NavigationLink { CharterDayView(grade: day, terms: draft.terms) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Day \(day.id) · \(day.percentage())%")
                        if let choice = trial.decisions[day.id] {
                            Text("\(choice.title) · $\(choice.cost)").font(.caption)
                        }
                    }
                }
            }
            ShareLink(item: trial.report(voyage)) { Label("Share trial", systemImage: "square.and.arrow.up") }
        }.navigationTitle(trial.course.rawValue)
    }
}

