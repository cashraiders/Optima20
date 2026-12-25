import SwiftUI

struct CharterBoard: View {
    @EnvironmentObject private var ledger: WakeLedgerStore
    @State private var draft: SailingCharter?
    @State private var baseline: WakeVoyage?
    @State private var message: String?
    @State private var withdrawing = false
    @State private var replacing: CharterStyle?
    @State private var previous: WatchCalendar?
    @State private var failure: String?

    var body: some View {
        let voyage = ledger.active
        List {
            if let current = draft {
                let score = CharterScore(current)
                header(current, score: score, voyage: voyage)
                if !voyage.isComplete { plan(current, voyage: voyage) }
                if !current.log.isEmpty { history(score, voyage: voyage) }
                if current.log.isEmpty && !voyage.isComplete {
                    stylePicker(voyage)
                    if voyage.charter != nil {
                        Button("Withdraw charter", role: .destructive) { withdrawing = true }
                    }
                }
            } else if voyage.isComplete {
                ContentUnavailableView("No charter signed", systemImage: "flag", description: Text("Choose goals under Ship operations before the next voyage closes."))
            }
        }
        .navigationTitle("Captain’s charter")
        .onAppear { if baseline == nil { reload(voyage) } }
        .safeAreaInset(edge: .bottom) {
            if let current = draft, !voyage.isComplete { commitBar(current, voyage) }
        }
        .alert("Withdraw this charter and clear its schedule?", isPresented: $withdrawing) {
            Button("Withdraw", role: .destructive) { commit(nil) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Charter could not be saved", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
        .confirmationDialog("Replace the draft goals and keep the calendar?",
                            isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }),
                            presenting: replacing) { style in
            Button("Use \(style.rawValue)") { draft?.terms = style.draft(for: voyage); message = nil }
        }
    }

    private func header(_ charter: SailingCharter, score: CharterScore, voyage: WakeVoyage) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                WakeFolioMark(title: charter == voyage.charter ? (voyage.isComplete ? "Final score" : "Signed") : "Unsaved draft")
                Text(charter.terms.name).font(WakeInk.deckTitle)
                Text("\(score.points()) / \(score.possiblePoints()) points · \(score.standing())").font(.subheadline.monospacedDigit())
                    .accessibilityIdentifier("charter.score")
                ProgressView(value: Double(score.points()), total: Double(max(1, score.possiblePoints()))).tint(WakeInk.teal)
                if let message, voyage.charter == charter { Text(message).font(.footnote).foregroundStyle(WakeInk.teal) }
            }.padding(.vertical, 6)
            if let grade = charter.nextGrade(voyage) {
                NavigationLink { CharterDayView(grade: grade, terms: charter.terms) } label: {
                    LabeledContent("Today’s estimate", value: "\(grade.percentage())%")
                }.accessibilityIdentifier("charter.today")
            }
            NavigationLink { medals(score) } label: { Label("Medal targets", systemImage: "medal") }
                .accessibilityIdentifier("charter.medals")
        } footer: {
            Text("Two to five goals score at each close. The primary goal counts twice. Earn a medal at arrival. Incident choices can change today’s estimate.")
        }
    }

    private func medals(_ score: CharterScore) -> some View {
        List {
            Section("Final score range") {
                Text("\(score.gradeRange().lowerBound)% – \(score.gradeRange().upperBound)%").font(WakeInk.deckTitle)
                Text("Perfect streak · \(score.longestRun()) days")
            }
            ForEach(CharterMedal.allCases) { medal in
                Section("\(medal.title) · \(medal.rawValue)%") {
                    Text(score.outlook(medal))
                    ProgressView(value: Double(min(medal.rawValue, score.gradeRange().lowerBound)), total: Double(medal.rawValue))
                }
            }
        }.navigationTitle("Medals")
    }

    private func plan(_ charter: SailingCharter, voyage: WakeVoyage) -> some View {
        Section("Orders") {
            NavigationLink {
                CharterGoalEditor(terms: termsBinding(charter), locked: !charter.log.isEmpty, voyage: voyage)
            } label: {
                Label("Goals · \(charter.terms.goals.count)", systemImage: "scope")
            }.accessibilityIdentifier("charter.goals")
            if voyage.day < voyage.days {
                NavigationLink {
                    CharterCalendarView(calendar: calendarBinding(charter), voyage: voyage)
                } label: {
                    Label("Watch calendar · \(charter.calendar.orders.count)", systemImage: "calendar")
                }.accessibilityIdentifier("charter.calendar")
            }
            NavigationLink {
                CharterTrialView(draft: charter, voyage: voyage) { calendar in
                    previous = draft?.calendar
                    draft?.calendar = calendar
                    message = nil
                }
            } label: { Label("Compare outcomes", systemImage: "arrow.triangle.branch") }
                .accessibilityIdentifier("charter.compare")
            if let previous, previous != charter.calendar {
                Button("Undo trial schedule") {
                    draft?.calendar = previous
                    self.previous = nil
                }
            }
            ForEach(charter.terms.feasibility(voyage), id: \.self) { tip in
                Text(tip).font(.footnote).foregroundStyle(WakeInk.orange)
            }
        }
    }

    private func history(_ score: CharterScore, voyage: WakeVoyage) -> some View {
        Section("Scored watches") {
            NavigationLink { CharterReview(score: score) } label: {
                Label("Performance review", systemImage: "chart.bar.xaxis")
            }.accessibilityIdentifier("charter.review")
            ForEach(score.grades.reversed()) { grade in
                NavigationLink("Day \(grade.id) · \(grade.percentage())%") {
                    CharterDayView(grade: grade, terms: score.terms)
                }
            }
            ShareLink(item: score.pointReport(voyage: voyage.name)) { Label("Share scorecard", systemImage: "square.and.arrow.up") }
        }
    }

    private func stylePicker(_ voyage: WakeVoyage) -> some View {
        Section {
            ForEach(CharterStyle.allCases) { style in
                Button { replacing = style } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(style.rawValue).font(.headline)
                        Text(style.defaults().1.map(\.rawValue).joined(separator: " · ")).font(.footnote).foregroundStyle(WakeInk.muted)
                    }
                }
            }
        } header: { Text("Start from a template") }
        footer: { Text("Terms lock after the first scored watch. Future orders remain editable.") }
    }

    private func commitBar(_ charter: SailingCharter, _ voyage: WakeVoyage) -> some View {
        HStack {
            Button("Reset draft") { reload(voyage) }.disabled(charter == voyage.charter)
            Spacer()
            Button(voyage.charter == nil ? "Sign charter" : "Save changes") { commit(charter) }
                .buttonStyle(.borderedProminent).tint(WakeInk.teal).foregroundStyle(WakeInk.onAccent)
                .disabled(ledger.busy || charter == voyage.charter || charter.terms.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("charter.save")
        }.padding().background(WakeInk.surface)
    }

    private func reload(_ voyage: WakeVoyage) {
        baseline = voyage
        draft = voyage.charter ?? (voyage.isComplete ? nil : SailingCharter(terms: CharterStyle.port.draft(for: voyage)))
        previous = nil
        message = nil
    }

    private func commit(_ value: SailingCharter?) {
        guard let baseline else { return }
        do {
            try ledger.postCharter(value, basedOn: baseline)
            reload(ledger.active)
            message = value == nil ? nil : "Saved for day \(ledger.active.day)."
        } catch { failure = ledger.storageNotice ?? error.localizedDescription }
    }

    private func termsBinding(_ fallback: SailingCharter) -> Binding<CharterTerms> {
        Binding(get: { draft?.terms ?? fallback.terms }, set: { terms in
            draft?.terms = terms
            message = nil
        })
    }

    private func calendarBinding(_ fallback: SailingCharter) -> Binding<WatchCalendar> {
        Binding(get: { draft?.calendar ?? fallback.calendar }, set: { schedule in
            draft?.calendar = schedule
            previous = nil
            message = nil
        })
    }
}

private struct CharterGoalEditor: View {
    @Binding var terms: CharterTerms
    let locked: Bool
    let voyage: WakeVoyage

    var body: some View {
        Form {
            Section {
                TextField("Charter name", text: Binding(get: { terms.name }, set: { terms.name = String($0.prefix(42)) }))
                Picker("Double points", selection: $terms.primary) {
                    ForEach(terms.goals) { goal in Text(goal.metric.rawValue).tag(goal.metric) }
                }
                if terms.goals.contains(where: { $0.metric == .specialty }) {
                    Picker("Flagship", selection: $terms.flagship) {
                        ForEach(ShipOffice.allCases) { Text($0.rawValue) }
                    }
                }
            } footer: { Text(locked ? "Targets locked after the first close." : "Use Sign charter or Save changes on the previous screen to keep edits.") }
            if !locked { options() }
            ForEach($terms.goals) { $clause in requirement($clause) }
        }.disabled(locked).navigationTitle("Charter goals")
    }

    private func options() -> some View {
        Section {
            Menu("Add a goal") {
                ForEach(terms.unselected()) { metric in
                    Button(metric.rawValue, systemImage: metric.symbol) { terms.include(metric) }
                }
            }.disabled(terms.goals.count == 5)
            HStack {
                Button("Ease all") { terms.adjustDifficulty(-1) }
                Spacer()
                Button("Raise all") { terms.adjustDifficulty(1) }.accessibilityIdentifier("charter.raise")
            }.buttonStyle(.borderless)
        }
    }

    private func requirement(_ binding: Binding<CharterClause>) -> some View {
        let clause = binding.wrappedValue
        let goal = clause.metric
        return Section {
            Label(goal.rawValue, systemImage: goal.symbol).font(.headline)
            Stepper(clause.instruction(terms: terms), value: binding.rank, in: 0...(goal.levels().count - 1))
            if goal == .savings {
                Text("Day \(voyage.day) floor · $\(clause.target(on: voyage.day, terms: terms)). Base $\(terms.dailyBase) per day left.")
            }
            if !locked && terms.goals.count > 2 {
                Button("Remove goal", role: .destructive) { terms.remove(goal) }
            }
        } footer: { Text(goal.definition(flagship: terms.flagship)) }
    }
}

