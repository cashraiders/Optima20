import SwiftUI

struct WakeDepartureScreen: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("wake.motion") private var motion = true
    @State private var traced = false

    var body: some View {
        ZStack {
            WakeChartPaper()
            VStack(spacing: 18) {
                ZStack {
                    ForEach(0..<3) { index in
                        Circle().strokeBorder(WakeInk.waterline.opacity(0.7), lineWidth: 1)
                            .padding(CGFloat(index * 16))
                    }
                    Circle().trim(from: 0.02, to: 0.28)
                        .stroke(AngularGradient(colors: [WakeInk.orange.opacity(0.01), WakeInk.orange], center: .center, startAngle: .degrees(8), endAngle: .degrees(100)), lineWidth: 4)
                        .rotationEffect(.degrees(traced ? 360 : 0))
                    WakeSignalMark().frame(width: 50, height: 50)
                }.frame(width: 142, height: 142)
                Text("Wake Ledger").font(WakeInk.deckTitle)
                WakeFolioLabel(text: "Loading Meridia")
            }.foregroundStyle(WakeInk.navy)
        }
        .onAppear {
            if motion && !reduceMotion {
                withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { traced = true }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private enum WakeBriefingPage: Int, CaseIterable {
    case readings, allocation, incident
    var title: String {
        switch self {
        case .readings: "Take the bridge"
        case .allocation: "Choose your first deck"
        case .incident: "Answer the call"
        }
    }
    var explanation: String {
        switch self {
        case .readings: "Orbit Meridia with one finger. Pinch to zoom or tap a deck to inspect its crew and supplies."
        case .allocation: "Pick a station to inspect when you open the bridge. You can try different crew and budget levels before you apply a plan."
        case .incident: "Open the orange flag, compare the cost and passenger impact, then record a response. Close the day to see the result in Logbook."
        }
    }
}

struct WakeBriefingBook: View {
    let finish: () -> Void
    @State private var page: WakeBriefingPage = .readings
    @EnvironmentObject private var coordinator: WakeCoordinator
    @EnvironmentObject private var ledger: WakeLedgerStore
    @AppStorage("wake.firstStation") private var firstStation = ""
    @AppStorage("wake.motion") private var motion = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focusTitle: Bool
    @State private var choice: WakeDepartment?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                WakeSignalMark().frame(width: 31, height: 31)
                WakeFolioLabel(text: "Wake Ledger")
                Spacer()
                Button("Skip guide", action: finish).font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44).foregroundStyle(WakeInk.orange)
            }.padding(.horizontal, 24)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if page == .readings {
                        Image("LinerPlate").resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: WakeInk.corner))
                            .accessibilityHidden(true)
                    }
                    WakeFolioLabel(text: "Bridge guide  /  0\(page.rawValue + 1) of 03", color: WakeInk.orange)
                    Text(page.title).font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .accessibilityAddTraits(.isHeader).accessibilityFocused($focusTitle)
                    Text(page.explanation).font(.body).foregroundStyle(WakeInk.muted).lineSpacing(4)
                    if page == .allocation { choices }
                    if page == .incident { alertExample }
                }
                .frame(maxWidth: 600, alignment: .leading).padding(24)
            }.id(page)
            HStack(spacing: 14) {
                if page != .readings {
                    Button { turn(-1) } label: { Image(systemName: "arrow.left").frame(width: 48, height: 52) }
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WakeInk.line))
                        .accessibilityLabel("Previous page")
                }
                Button {
                    if page == .incident {
                        firstStation = choice?.rawValue ?? ""
                        if let choice {
                            coordinator.open(.bridge)
                            coordinator.focus(choice)
                        }
                        finish()
                    } else { turn(1) }
                } label: {
                    WakeActionFace(title: page == .incident ? "Open the bridge" : "Continue", icon: "arrow.right")
                }.buttonStyle(.plain).accessibilityIdentifier("briefing.next")
            }.padding(.horizontal, 24).padding(.bottom, 16)
        }
        .padding(.top, 6)
        .foregroundStyle(WakeInk.navy).tint(WakeInk.orange)
        .background(WakeChartPaper())
        .onAppear { choice = WakeDepartment(rawValue: firstStation) }
    }

    private func turn(_ offset: Int) {
        guard let next = WakeBriefingPage(rawValue: page.rawValue + offset) else { return }
        withAnimation(reduceMotion || !motion ? nil : .easeOut(duration: 0.2)) { page = next }
        focusTitle = true
    }

    private var choices: some View {
        VStack(spacing: 0) {
            ForEach(WakeDepartment.allCases) { department in
                Button {
                    choice = choice == department ? nil : department
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: department.symbol).frame(width: 24).foregroundStyle(WakeInk.teal)
                        Text(department.title)
                        Spacer()
                        Text("\(ledger.active.allocation(for: department).crew) crew")
                            .font(.footnote.monospacedDigit()).foregroundStyle(WakeInk.muted)
                        Image(systemName: choice == department ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(choice == department ? WakeInk.orange : WakeInk.muted)
                    }.padding(.horizontal, 12).frame(minHeight: 52).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("guide." + department.rawValue)
            }
        }.background(WakeInk.surface, in: RoundedRectangle(cornerRadius: WakeInk.corner))
    }

    private var alertExample: some View {
        let voyage = ledger.active
        return VStack(alignment: .leading, spacing: 13) {
            Image(systemName: voyage.pendingIncident == nil ? "book.pages" : "flag.fill")
                .font(.largeTitle).foregroundStyle(WakeInk.orange)
            WakeFolioLabel(text: "Day \(voyage.day)  /  " + voyage.name, color: WakeInk.orange)
            Text(voyage.pendingIncident?.title ?? "Watch recorded").font(WakeInk.headline)
            Text(voyage.pendingIncident?.detail ?? "Review your last decisions under Logbook.")
                .foregroundStyle(WakeInk.muted)
        }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
        .background(WakeInk.peach, in: RoundedRectangle(cornerRadius: WakeInk.corner))
    }
}
