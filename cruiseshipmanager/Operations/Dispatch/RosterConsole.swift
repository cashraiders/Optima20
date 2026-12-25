import SwiftUI

struct RosterConsole: View {
    @Binding var station: RosterStation
    let voyage: WakeVoyage
    @State private var note: String?

    var body: some View {
        let board = station.board(voyage)
        let result = board.closeout()
        List {
            Section {
                readiness(result)
                NavigationLink { WatchBill(board: board) } label: {
                    Label("Watch bill", systemImage: "calendar.day.timeline.left")
                }.accessibilityIdentifier("roster.bill")
                NavigationLink { CrewDirectory(station: $station, voyage: voyage) } label: {
                    LabeledContent("Crew directory", value: "\(board.exceptions().count) to review")
                }.accessibilityIdentifier("roster.people")
            }
            priorities(board)
            Section("Professional development") {
                NavigationLink { ShipSchool(station: $station, voyage: voyage) } label: {
                    Label("Training room", systemImage: "graduationcap")
                }.accessibilityIdentifier("roster.training")
                NavigationLink { RotationOutlook(station: $station, voyage: voyage) } label: {
                    Label("Compare rotations", systemImage: "chart.bar.xaxis")
                }.accessibilityIdentifier("roster.compare")
                NavigationLink { RotationLog(station: station, board: board) } label: {
                    Label("Workload & expenses", systemImage: "clock")
                }
            }
        }
        .scrollContentBackground(.hidden).background(WakeInk.paper)
    }

    private func readiness(_ result: RotationDay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            WakeFolioMark(title: "Service quality  /  Day \(voyage.day)")
            Text("\(result.quality)/100").font(.largeTitle.bold().monospacedDigit())
            ProgressView(value: Double(result.quality), total: 100).tint(WakeInk.teal)
            Text("\(voyage.allocatedCrew) working · \(28 - voyage.allocatedCrew) off shift")
            Text("\(result.relief) need relief · \(result.declined) requests missed").font(.callout).foregroundStyle(WakeInk.muted)
            Text("Each person fills one of the seats posted in Departments. Change the split across shifts here.").font(.footnote)
        }.padding(.vertical, 4)
    }

    private func priorities(_ board: DutyBoard) -> some View {
        Section("Rotation rules") {
            Picker("Match by", selection: $station.aim) {
                ForEach(CrewAim.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("Demand", selection: $station.pattern) {
                ForEach(ServicePattern.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if board.peakMiss > 0 {
                Button("Match today’s peak · \(board.peakMiss) gaps") { station.pattern = .expected(voyage) }
            }
            Picker("Paid breaks", selection: $station.breakMinutes) {
                ForEach([0,15,30], id: \.self) { Text("\($0) min").tag($0) }
            }
            Button("Protect rest for tired crew") { protect() }
            if !station.requests.isEmpty {
                Button("Clear today’s \(station.requests.count) preferences") { station.requests.removeAll(); note = nil }
            }
            if let note { Text(note).font(.footnote).foregroundStyle(WakeInk.teal) }
        }
    }

    private func protect() {
        let count = station.protectRest(voyage)
        note = count == 0 ? "No extra rest slots available or no tired crew without requests." : "Requested rest for \(count) people. Check the directory for conflicts."
    }
}

private struct WatchBill: View {
    let board: DutyBoard
    @State private var period: DutyPeriod = .dawn

    var body: some View {
        List {
            Section {
                Picker("Shift", selection: $period) {
                    ForEach(DutyPeriod.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                Text("\(period.hours) · \(board.lines.filter { $0.slot?.period == period }.count) on duty").font(.headline)
            }
            ForEach(WakeDepartment.allCases) { trade in
                Section(trade.title) {
                    let workers = board.byShift(period, task: trade)
                    if workers.isEmpty { Text("No service scheduled").foregroundStyle(WakeInk.muted) }
                    ForEach(workers) { person in position(person, trade: trade) }
                }
            }
        }.navigationTitle("Watch bill")
    }

    private func position(_ line: DutyLine, trade: WakeDepartment) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            LabeledContent(line.member.displayName(), value: line.slot?.lead == true ? "Lead" : "Team")
            Text("Skill \(line.member.proficiency(trade))/5 · Service \(line.satisfaction)%").font(.footnote)
            if let mentor = line.coachedBy { Text("With \(board.lines[mentor].member.displayName())").foregroundStyle(WakeInk.teal) }
            if line.requiresRelief() { Label("Relief needed", systemImage: "clock.badge.exclamationmark").foregroundStyle(WakeInk.orange) }
        }
    }
}

private struct CrewDirectory: View {
    @Binding var station: RosterStation
    let voyage: WakeVoyage
    @State private var filter = DutyFilter.all
    @State private var department: WakeDepartment?
    @State private var query = ""

    var body: some View {
        let board = station.board(voyage)
        let rows = board.personnel(filter, query: query, station: department)
        List {
            Section {
                Picker("Show", selection: $filter) {
                    ForEach(DutyFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Assigned to", selection: $department) {
                    Text("Any department").tag(WakeDepartment?.none)
                    ForEach(WakeDepartment.allCases) { Text($0.title).tag(Optional($0)) }
                }
            }
            Section("\(rows.count) of \(board.lines.count) crew") {
                if rows.isEmpty { Button("Clear filters") { filter = .all; department = nil; query = "" } }
                ForEach(rows) { line in
                    NavigationLink { PersonalOrder(station: $station, voyage: voyage, id: line.id) } label: { badge(line) }
                        .accessibilityIdentifier("crew.person.\(line.id)")
                }
            }
        }
        .searchable(text: $query, prompt: "Name, duty or number")
        .navigationTitle("Crew directory")
    }

    private func badge(_ line: DutyLine) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(line.member.displayName()).font(.headline)
            Text(line.dutyText()).font(.subheadline)
            Text("Fatigue \(line.final.fatigue)/20 · Morale \(line.final.morale)%").font(.footnote).foregroundStyle(WakeInk.muted)
            if !line.flags().isEmpty { Text(line.flags().joined(separator: " · ")).font(.caption).foregroundStyle(WakeInk.orange) }
        }
    }
}

private struct PersonalOrder: View {
    @Binding var station: RosterStation
    let voyage: WakeVoyage
    let id: Int
    @State private var choosingSwap = false

    var body: some View {
        let board = station.board(voyage)
        let line = board.lines[id]
        Form {
            Section("Projected duty") {
                Text(line.dutyText()).font(.headline)
                if line.declined { Text("The roster could not meet this request. Review competing requests or free up a seat.").foregroundStyle(WakeInk.orange) }
                LabeledContent("Fatigue", value: "\(line.member.fatigue) → \(line.final.fatigue)/20")
                LabeledContent("Morale", value: "\(line.member.morale) → \(line.final.morale)%")
                LabeledContent("Preferred shift", value: line.member.preference.rawValue)
                if let slot = line.slot { LabeledContent("Rest before shift", value: "\(slot.period.restHours(after: line.member.previous)) h") }
            }
            preferences()
            skills(line)
            Section {
                Button("Request a swap") { choosingSwap = true }
            }
        }
        .navigationTitle(line.member.displayName())
        .sheet(isPresented: $choosingSwap) {
            NavigationStack { swapList(line, board: board) }
        }
    }

    private func preference<T>(_ path: WritableKeyPath<DutyRequest,T>) -> Binding<T> {
        Binding {
            (station.requests[id] ?? DutyRequest())[keyPath: path]
        } set: { value in
            var request = station.requests[id] ?? DutyRequest()
            request[keyPath: path] = value
            station.request(request, for: id)
        }
    }

    private func preferences() -> some View {
        Section {
            Toggle("Off shift", isOn: preference(\.rest))
            if station.requests[id]?.rest == true {
                Picker("Off-shift class", selection: preference(\.course)) {
                    Text("Rest only").tag(WakeDepartment?.none)
                    ForEach(WakeDepartment.allCases) { Text($0.title).tag(Optional($0)) }
                }
            } else {
                Picker("Duty", selection: preference(\.trade)) {
                    Text("Any duty").tag(WakeDepartment?.none)
                    ForEach(WakeDepartment.allCases) { Text($0.title).tag(Optional($0)) }
                }
                Picker("Shift", selection: preference(\.period)) {
                    Text("Any shift").tag(DutyPeriod?.none)
                    ForEach(DutyPeriod.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }
            }
            if station.requests[id] != nil { Button("Clear request") { station.requests[id] = nil } }
        } header: { Text("Today’s preference") } footer: {
            Text("Requests expire at close. The schedule balances competing requests and always respects department headcounts.")
        }
    }

    private func skills(_ line: DutyLine) -> some View {
        Section("Skills · Specialty in \(line.member.specialty.title.lowercased())") {
            ForEach(WakeDepartment.allCases) { department in
                LabeledContent(department.title, value: "\(line.member.proficiency(department)) → \(line.final.proficiency(department))/5")
            }
            LabeledContent("Prior training", value: "\(line.member.trainingHours) hours")
        }
    }

    private func swapList(_ line: DutyLine, board: DutyBoard) -> some View {
        let options = station.possibleSwaps(for: line, board: board)
        return List {
            Text("Ranked by the change in combined service points before coaching. A swap requests both new assignments.")
                .font(.footnote)
            if options.isEmpty { Text("No other duties are available.") }
            ForEach(options) { candidate in
                Button {
                    station.exchange(line, candidate)
                    choosingSwap = false
                } label: {
                    VStack(alignment: .leading) {
                        Text(candidate.member.displayName()).font(.headline)
                        Text(candidate.dutyText()).font(.callout)
                        Text("Change · \(station.swapGain(line, candidate).formatted(.number.sign(strategy: .always()))) points")
                    }
                }
            }
        }.navigationTitle("Swap with").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Cancel") { choosingSwap = false } }
    }
}

private struct ShipSchool: View {
    @Binding var station: RosterStation
    let voyage: WakeVoyage
    @State private var note: String?

    var body: some View {
        let board = station.board(voyage)
        Form {
            Section {
                Stepper("Class seats · \(station.classSeats)", value: $station.classSeats, in: 0...6)
                Picker("Default class", selection: $station.subject) {
                    ForEach(WakeDepartment.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Pair mentors on duty", isOn: $station.mentoring)
                Button("Offer \(station.recommendCourse(voyage).title.lowercased()) training") { enroll() }
                if let note { Text(note).foregroundStyle(WakeInk.teal) }
            } footer: {
                Text("Classes take four off-shift hours. Fatigue above 12 blocks tuition. Qualified leads can tutor one novice on the same watch.")
            }
            Section("After today’s watch") {
                ForEach(WakeDepartment.allCases) { trade in
                    LabeledContent(trade.title, value: "\(board.readyLeads(trade)) leads · +\(board.trainingDelta(trade)) skill")
                }
            }
            Section("Participants") {
                let trainees = board.personnel(.classList, query: "", station: nil)
                if trainees.isEmpty { Text("No students assigned.") }
                ForEach(trainees) { trainee in
                    NavigationLink { PersonalOrder(station: $station, voyage: voyage, id: trainee.id) } label: {
                        LabeledContent(trainee.member.displayName(), value: trainee.course?.title ?? "Mentored")
                    }
                }
            }
        }.navigationTitle("Training room")
    }

    private func enroll() {
        let subject = station.recommendCourse(voyage)
        station.subject = subject
        let seats = station.offerTuition(voyage, task: subject)
        note = seats > 0 ? "\(seats) priority class requests filed." : "No free class places. Updated the default class."
    }
}

private struct RotationOutlook: View {
    @Binding var station: RosterStation
    let voyage: WakeVoyage
    @State private var results: [RotationComparison] = []

    var body: some View {
        List {
            Text("Projects the current headcounts to arrival. Personal requests expire after today. Future incidents and changes to other offices are excluded.").font(.footnote)
            if results.isEmpty { ProgressView("Comparing four rotations") }
            ForEach(results) { option in
                Section {
                    Button { station.aim = option.aim } label: { comparison(option) }.buttonStyle(.plain)
                    if option.aim == station.aim {
                        ForEach(option.days) { day in
                            LabeledContent("Day \(day.day)", value: "\(day.quality)% service · \(day.fatigue)/20 fatigue")
                        }
                    }
                }
            }
        }
        .navigationTitle("Compare rotations")
        .task {
            let input = station, course = voyage
            let job = Task.detached(priority: .userInitiated) { RotationComparison.evaluate(input, voyage: course) }
            let options = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
            if !Task.isCancelled { results = options }
        }
    }

    private func comparison(_ option: RotationComparison) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(option.aim.rawValue, systemImage: station.aim == option.aim ? "checkmark.circle.fill" : "circle")
                .font(.headline).foregroundStyle(WakeInk.teal)
            Text("Mean quality \(option.average(\.quality))% · Morale \(option.average(\.morale))%")
            Text(option.periodSummary()).font(.footnote).foregroundStyle(WakeInk.muted)
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}

private struct RotationLog: View {
    let station: RosterStation
    let board: DutyBoard

    var body: some View {
        List {
            Section("By the end of today") {
                ForEach(board.equityReport(), id: \.0) { metric in LabeledContent(metric.0, value: metric.1) }
            }
            Section("Today’s costs") {
                ForEach(board.expenseItems(), id: \.0) { item in LabeledContent(item.0, value: WakeWorkingFormat.dollars(item.1)) }
                LabeledContent("Capped charge", value: WakeWorkingFormat.dollars(board.closeout().cost))
            }
            Section("Closed shifts") {
                if station.log.isEmpty { Text("The first entry is recorded when the day closes.") }
                ForEach(station.log.reversed()) { record in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Day \(record.day) · \(record.quality)% quality").font(.headline)
                        Text("\(record.relief) relief flags · \(record.skills) skill gains · $\(record.cost)").font(.subheadline)
                    }
                }
            }
        }.navigationTitle("Workload & expenses")
    }
}
