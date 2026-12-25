import SwiftUI

struct WakeBridgeScreen: View {
    @EnvironmentObject private var ledger: WakeLedgerStore
    @EnvironmentObject private var coordinator: WakeCoordinator
    @EnvironmentObject private var library: MeridiaLibrary
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("wake.motion") private var motion = true
    @State private var confirmingClose = false
    @State private var draft: WakeAllocation?
    @State private var failure: String?
    @State private var onScreen = false
    @State private var compactHeight = false
    private var voyage: WakeVoyage { ledger.active }
    private var station: WakeDepartment? { coordinator.station }
    private var proposed: WakeVoyage {
        var next = voyage
        if let station, let draft { next.allocations[station] = draft }
        return next
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: compactHeight ? 11 : 16) {
                    masthead.id("top")
                    if let notice = ledger.storageNotice {
                        NavigationLink { WakeArchiveScreen() } label: {
                            Label(notice, systemImage: "externaldrive.badge.exclamationmark")
                                .font(.subheadline).multilineTextAlignment(.leading)
                        }
                    }
                    shipStage
                    if let station {
                        stationInspector(station)
                    } else {
                        readings
                        watchBrief
                    }
                }
                .padding(.horizontal, WakeInk.margin)
                .padding(.top, 5).padding(.bottom, 32)
                .frame(maxWidth: 680).frame(maxWidth: .infinity)
            }
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.size.height < 705
            } action: { isShort in
                compactHeight = isShort
            }
            .onChange(of: voyage.allocations) { _, _ in
                // A plan posted from a different tab supersedes any uncommitted deck preview.
                draft = nil
                failure = nil
            }
            .onChange(of: voyage.id) { _, _ in reader.scrollTo("top", anchor: .top) }
            .onChange(of: station) { _, _ in
                draft = nil
                failure = nil
                if station != nil { reader.scrollTo("scene", anchor: .top) }
            }
        }
        .background(WakeChartPaper())
        .toolbar(.hidden, for: .navigationBar)
        .foregroundStyle(WakeInk.navy)
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .alert(voyage.day == voyage.days ? "Complete this passage?" : "Close day \(voyage.day)?", isPresented: $confirmingClose) {
            Button("Keep planning", role: .cancel) {}
            Button("Close day") { _ = ledger.advanceWatch() }
        } message: {
            let estimate = voyage.forecast
            Text("Charge \(WakeWorkingFormat.dollars(estimate.charge)) to the reserve and file the watch. Projected guest mood is \(estimate.moodAfterClose)%.")
        }
    }

    private var masthead: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                WakeSignalMark().frame(width: 27, height: 27)
                WakeFolioLabel(text: "Wake Ledger", color: WakeInk.navy)
                Spacer()
                Button { coordinator.show(.passages) } label: {
                    Label("Voyages", systemImage: "square.stack.3d.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(WakeInk.orange).frame(minHeight: 44)
                }.buttonStyle(.plain)
            }
            Text(voyage.name).font(.system(.largeTitle, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                Text(voyage.route.origin)
                Image(systemName: "arrow.right").font(.caption)
                Text(voyage.route.destination)
                Spacer(minLength: 4)
                Text(voyage.isComplete ? "Arrived" : "Day \(voyage.day) of \(voyage.days)")
                    .font(.subheadline.bold()).foregroundStyle(WakeInk.teal)
            }.font(.subheadline).foregroundStyle(WakeInk.muted)
        }
    }

    private var shipStage: some View {
        VStack(spacing: 0) {
            ZStack {
                if library.phase == .available, let source = library.prototype {
                    MeridiaViewport(source: source, voyage: voyage, selection: $coordinator.station,
                                    reset: coordinator.resetSerial,
                                    visible: phase == .active && onScreen && coordinator.tab == .bridge && coordinator.overlay == nil,
                                    reduceMotion: reduceMotion || !motion, crewDraft: draft?.crew, budgetDraft: draft?.budget)
                } else if library.phase == .loading {
                    ProgressView("Loading decks")
                } else {
                    VStack(spacing: 9) {
                        Image(systemName: "ferry").font(.largeTitle)
                        Text(library.failure).font(.subheadline)
                        Button("Reload ship") { Task { await library.prepare() } }.frame(minHeight: 44)
                    }.padding().multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity).frame(height: typeSize.isAccessibilitySize ? 290 : (compactHeight ? 176 : 242))
            .background {
                WakeSoundings()
                if library.phase == .available {
                    WakeReticle().allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .overlay(alignment: .topLeading) {
                if library.phase == .available {
                    WakeFolioLabel(text: station.map { "Deck " + $0.deckCode } ?? "Deck view", color: WakeInk.teal)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(WakeInk.paper.opacity(0.9), in: Capsule())
                        .padding(.top, 10).padding(.leading, 8).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if library.phase == .available {
                    Button { coordinator.overview() } label: {
                        Image(systemName: "viewfinder").font(.title3).foregroundStyle(WakeInk.navy)
                            .frame(width: 32, height: 32)
                            .background(WakeInk.paper.opacity(0.84), in: Circle())
                            .frame(width: 46, height: 46).contentShape(Rectangle())
                    }.accessibilityLabel("Reset ship view").accessibilityIdentifier("ship.reset")
                }
            }
            .id("scene")
            stationStrip
        }.clipShape(RoundedRectangle(cornerRadius: WakeInk.corner))
        .overlay(RoundedRectangle(cornerRadius: WakeInk.corner).strokeBorder(WakeInk.line).allowsHitTesting(false))
        .shadow(color: WakeInk.cardShadow, radius: 8, y: 4)
    }

    private var stationStrip: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            ForEach(WakeDepartment.allCases) { department in
                let selected = station == department
                let alerted = voyage.pendingIncident?.department == department
                let label = department == .entertainment ? "Shows" : department.title
                Button {
                    if selected { coordinator.overview() } else { coordinator.focus(department) }
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: department.symbol).font(.system(size: 17, weight: .semibold))
                            .frame(height: 20)
                            .overlay(alignment: .topTrailing) {
                                if alerted { Circle().fill(WakeInk.signal).frame(width: 7,height: 7).offset(x: 6,y: -2) }
                            }
                        Text(label).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(selected ? WakeInk.teal : WakeInk.navy)
                    .padding(.vertical, 11).frame(maxWidth: .infinity)
                    .background(selected ? WakeInk.tint : WakeInk.surface).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(department.title + (alerted ? ", open incident" : ""))
                .accessibilityIdentifier("ship." + department.rawValue)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.background(WakeInk.surface)
    }

    @ViewBuilder private func stationInspector(_ department: WakeDepartment) -> some View {
        let old = voyage.allocation(for: department)
        let plan = draft ?? old
        let score = Int((proposed.coverage(for: department) * 100).rounded())
        VStack(alignment: .leading, spacing: compactHeight ? 8 : 12) {
            HStack {
                Text(department.title).font(WakeInk.headline)
                Spacer()
                Text("\(score)% covered").font(.subheadline.bold().monospacedDigit()).foregroundStyle(WakeInk.teal)
            }
            if !compactHeight || voyage.isComplete {
                Text(department.brief).font(.subheadline).foregroundStyle(WakeInk.muted)
            }
            if voyage.isComplete {
                Text("\(old.crew) crew  ·  \(WakeWorkingFormat.dollars(old.budget)) per day")
                Button("All decks") { coordinator.overview() }.frame(minHeight: 44)
            } else {
                let target = voyage.serviceTarget(for: department)
                Text("\(voyage.demandProfile.windowName) target  ·  \(target.crew) crew  ·  \(WakeWorkingFormat.dollars(target.budget))")
                    .font(.footnote.weight(.medium)).foregroundStyle(WakeInk.teal)
                allocationRow("Crew", value: "\(plan.crew)", department: department, plan: plan, isCrew: true)
                allocationRow("Daily budget", value: WakeWorkingFormat.dollars(plan.budget), department: department, plan: plan, isCrew: false)
                Text("\(proposed.crewCapacity - proposed.allocatedCrew) crew free  ·  \(WakeWorkingFormat.dollars(proposed.forecast.reserveAfterClose)) after today’s plan")
                    .font(.footnote).foregroundStyle(WakeInk.muted)
                if let failure { Text(failure).foregroundStyle(WakeInk.orange) }
                HStack(spacing: 18) {
                    Button("Cancel") { coordinator.overview() }.frame(minHeight: 44).accessibilityIdentifier("ship.cancel")
                    Button {
                        if ledger.setAllocation(for: department, crew: plan.crew, budget: plan.budget) {
                            coordinator.overview()
                        } else { failure = "Could not apply the plan. Check the crew and reserve." }
                    } label: { WakeActionFace(title: "Apply plan", icon: "checkmark") }
                        .buttonStyle(.plain).accessibilityIdentifier("ship.commit")
                }
            }
        }
    }

    private func allocationRow(_ title: String, value: String, department: WakeDepartment, plan: WakeAllocation, isCrew: Bool) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            ForEach([-1, 1], id: \.self) { change in
                let nextCrew = plan.crew + (isCrew ? change : 0)
                let nextBudget = plan.budget + (isCrew ? 0 : change * 50)
                let allowed = ledger.canAllocate(for: department, crew: nextCrew, budget: nextBudget)
                if change == 1 { Text(value).font(.headline.monospacedDigit()).frame(minWidth: 58) }
                Button { draft = WakeAllocation(crew: nextCrew, budget: nextBudget) } label: {
                    Image(systemName: change == 1 ? "plus" : "minus").frame(width: 44,height: 44)
                        .background(WakeInk.surface, in: Circle()).foregroundStyle(allowed ? WakeInk.orange : WakeInk.muted)
                }
                .disabled(!allowed).accessibilityLabel((change == 1 ? "Add " : "Remove ") + (isCrew ? "one crew member" : "50 dollars"))
                .accessibilityIdentifier("ship." + (isCrew ? "crew" : "funds") + (change == 1 ? ".plus" : ".minus"))
            }
        }
    }

    private var readings: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return layout {
            reading("Guest mood", "\(voyage.mood)%", "face.smiling", WakeInk.teal)
            reading("Reserve", WakeWorkingFormat.dollars(voyage.cash), "banknote", WakeInk.orange)
            reading("Crew posted", "\(voyage.allocatedCrew)/\(voyage.crewCapacity)", "person.2", WakeInk.navy)
        }.padding(.vertical, 4)
    }

    private func reading(_ title: String, _ value: String, _ symbol: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(color).font(.subheadline.weight(.semibold))
            Text(value).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.73).contentTransition(.numericText())
            Text(title).font(.caption).foregroundStyle(WakeInk.muted)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    @ViewBuilder private var watchBrief: some View {
        if let incident = voyage.pendingIncident {
            Button { coordinator.show(.incident) } label: {
                HStack(spacing: 14) {
                    Image(systemName: "flag.fill").foregroundStyle(WakeInk.orange)
                    VStack(alignment: .leading, spacing: 6) {
                        WakeFolioLabel(text: "Open incident  /  " + incident.department.title, color: WakeInk.orange)
                        Text(incident.title).font(.headline).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 2)
                    Image(systemName: "arrow.up.right").font(.headline).foregroundStyle(WakeInk.orange)
                }
                .padding(17).frame(maxWidth: .infinity, alignment: .leading)
                .background(WakeInk.peach, in: RoundedRectangle(cornerRadius: 16))
            }.buttonStyle(.plain).accessibilityIdentifier("bridge.incident")
        } else if voyage.isComplete {
            Text("Arrived in \(voyage.route.destination)").font(WakeInk.headline)
            Button { coordinator.open(.logbook) } label: { WakeActionFace(title: "Read passage log", icon: "book.pages") }
                .buttonStyle(.plain)
        } else {
            Text("Today’s plan  ·  \(WakeWorkingFormat.dollars(voyage.forecast.charge))")
                .font(.subheadline.weight(.semibold)).foregroundStyle(WakeInk.muted)
            Button { confirmingClose = true } label: {
                WakeActionFace(title: voyage.day == voyage.days ? "Complete passage" : "Close day \(voyage.day)", icon: "checkmark")
            }.buttonStyle(.plain).accessibilityIdentifier("bridge.close")
        }
        if !voyage.isComplete || voyage.runningOffices || voyage.charter != nil {
            NavigationLink { OperationsHub() } label: {
                HStack(spacing: 10) {
                    Label(voyage.isComplete ? "Operations ledger" : "Ship operations", systemImage: "switch.2")
                    Spacer(minLength: 0)
                    if voyage.runningOffices && !voyage.isComplete {
                        Text("$\(voyage.settlement().extra) extra").font(.caption.monospacedDigit())
                    }
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(WakeInk.teal)
                .padding(.horizontal, 15).frame(minHeight: 50)
                .background(WakeInk.tint, in: RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.plain).accessibilityIdentifier("bridge.operations")
        }
        if !voyage.isComplete {
            NavigationLink { WakePlanningLab() } label: {
                HStack {
                    Label("Planning lab", systemImage: "slider.horizontal.3")
                    Spacer()
                    Text("Compare plans").font(.caption).foregroundStyle(WakeInk.muted)
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(.subheadline.weight(.semibold)).padding(.horizontal, 15).frame(minHeight: 52)
                .background(WakeInk.surface, in: RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.plain).accessibilityIdentifier("bridge.planner")
            Button { coordinator.open(.departments) } label: {
                HStack { Label("Department assignments", systemImage: "person.2"); Spacer(); Image(systemName: "arrow.right") }
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44).foregroundStyle(WakeInk.teal)
            }.buttonStyle(.plain)
        }
    }
}

private struct WakeReticle: View {
    var body: some View {
        Canvas { context, size in
            for i in 0...40 {
                let x = 14 + (size.width - 28) * CGFloat(i) / 40
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: size.height - 11))
                tick.addLine(to: CGPoint(x: x, y: size.height - (i.isMultiple(of: 5) ? 18 : 14)))
                context.stroke(tick, with: .color(WakeInk.muted.opacity(0.56)), lineWidth: 1)
            }
        }
    }
}

private struct WakeSoundings: View {
    var body: some View {
        Canvas { context, size in
            let field = Path(CGRect(origin: .zero, size: size))
            context.fill(field, with: .linearGradient(Gradient(colors: [WakeInk.sea, WakeInk.surface]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            for index in 0..<18 {
                let row = CGFloat(index) * 13
                var line = Path()
                line.move(to: CGPoint(x: 0, y: row + 70))
                line.addCurve(to: CGPoint(x: size.width * 1.1, y: row - 40),
                              control1: CGPoint(x: size.width * 0.32, y: row - 52),
                              control2: CGPoint(x: size.width * 0.67, y: row + 92))
                context.stroke(line, with: .color(WakeInk.waterline.opacity(0.23)), lineWidth: 0.65)
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}
