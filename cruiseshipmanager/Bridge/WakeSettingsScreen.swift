import StoreKit
import SwiftUI

struct WakeSettingsScreen: View {
    @EnvironmentObject private var coordinator: WakeCoordinator
    @AppStorage("wake.motion") private var motion = true
    @AppStorage("wake.sound") private var sound = false
    @Environment(\.accessibilityReduceMotion) private var systemReduction
    @Environment(\.requestReview) private var requestReview

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                WakeWorkingHeader(mark: "Ship’s office", title: "Settings", detail: "Choose how the bridge responds and manage your voyage book.")
                VStack(spacing: 0) {
                    WakePreferenceRow(title: "Deck motion", symbol: "move.3d", enabled: $motion)
                        .accessibilityIdentifier("settings.motion")
                    if systemReduction {
                        Text("Reduce Motion is active in iOS. Camera transitions and radar motion are paused.")
                            .font(.footnote).foregroundStyle(WakeInk.muted).padding(.horizontal,16).padding(.bottom,12)
                    }
                    Divider()
                    WakePreferenceRow(title: "Logbook sounds", symbol: "speaker.wave.2", enabled: $sound)
                        .accessibilityIdentifier("settings.sound")
                        .onChange(of: sound) { _, enabled in if enabled { Task { await WakeChime.shared.play() } } }
                }
                .buttonStyle(.plain)
                .officeBinding()
                VStack(spacing: 0) {
                    NavigationLink { HarborReferenceShelf() } label: { WakeOfficeRow(name: "Port directory", symbol: "map") }
                    Divider()
                    NavigationLink { WakeArchiveScreen() } label: { WakeOfficeRow(name: "Data management", symbol: "externaldrive") }
                    Divider()
                    Button { coordinator.show(.tutorial) } label: { WakeOfficeRow(name: "Guide to the bridge", symbol: "flag") }
                }.buttonStyle(.plain).officeBinding()
                VStack(spacing: 0) {
                    Link(destination: WakePublication.privacy) { WakeOfficeRow(name: "Privacy policy", symbol: "hand.raised", external: true) }
                        .accessibilityIdentifier("settings.privacy")
                    Divider()
                    Link(destination: WakePublication.support) { WakeOfficeRow(name: "Contact", symbol: "envelope", external: true) }
                        .accessibilityIdentifier("settings.contact")
                    Divider()
                    Button { requestReview() } label: { WakeOfficeRow(name: "Rate App", symbol: "star") }
                        .accessibilityIdentifier("settings.rate")
                }.buttonStyle(.plain).officeBinding()
            }
            .padding(WakeInk.margin).frame(maxWidth: 650).frame(maxWidth: .infinity)
        }
        .background(WakeChartPaper())
        .toolbar(.hidden, for: .navigationBar)
        .foregroundStyle(WakeInk.navy)
    }
}

/// The whole row is the target. The text and symbol communicate state independently of tint.
private struct WakePreferenceRow: View {
    let title: String
    let symbol: String
    @Binding var enabled: Bool

    var body: some View {
        Button {
            enabled.toggle()
        } label: {
            HStack(spacing: WakeInk.gap) {
                Image(systemName: symbol).frame(width: 27)
                Text(title).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Text(enabled ? "On" : "Off").font(.body.weight(.medium))
                    Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                }
                .fixedSize()
                .foregroundStyle(enabled ? WakeInk.teal : WakeInk.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(enabled ? "On" : "Off"))
        .accessibilityHint("Toggles this preference.")
    }
}

private struct WakeOfficeRow: View {
    let name: String
    let symbol: String
    var external = false
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 27).foregroundStyle(WakeInk.orange)
            Text(name).font(.body.weight(.medium))
            Spacer()
            Image(systemName: external ? "arrow.up.right" : "chevron.right").font(.caption.weight(.bold)).foregroundStyle(WakeInk.muted)
        }
        .padding(.horizontal, 15).padding(.vertical, 16).contentShape(Rectangle())
    }
}

private extension View {
    func officeBinding() -> some View {
        self
            .background(WakeInk.surface, in: RoundedRectangle(cornerRadius: WakeInk.corner))
            .overlay(RoundedRectangle(cornerRadius: WakeInk.corner).strokeBorder(WakeInk.line).allowsHitTesting(false))
    }
}

private struct WakePrivacyScreen: View {
    var body: some View {
        WakePaperScroll {
            WakeWorkingHeader(mark: "Wake Ledger", title: "Privacy policy", detail: "Your voyage book stays on this device. Wake Ledger has no account, ads, analytics or tracking.")
            Text("Local records").font(.headline)
            Text("Voyage names, decisions, saved plans and watch reports are stored in the app’s private files. Settings and directory preferences use local storage. Export creates a copy at a destination you select. Reset voyages removes the app’s voyage history. Exported copies are yours to manage.")
            Text("Optional network access").font(.headline)
            Text("The onboard directory works offline. If you connect a compatible host, the app checks for updated port notes when connectivity returns. A coverage check sends only the resource figures shown in its form. The host can see network metadata such as your IP address and may keep access logs under its own policy.")
            Text("The ship uses a virtual camera. Wake Ledger does not access your phone’s camera or location.")
            Link("Online privacy policy", destination: WakePublication.privacy)
        }.foregroundStyle(WakeInk.navy).navigationTitle("Privacy")
    }
}

private struct WakeAboutScreen: View {
    var body: some View {
        WakePaperScroll {
            WakeSignalMark().frame(width: 54, height: 54)
            WakeWorkingHeader(mark: "Shipboard operations workbook", title: "Wake Ledger", detail: "Plan the day aboard Meridia. Each voyage is a practice exercise with a shared reserve and crew sheet.")
            Text("How the readings work").font(.headline)
            Text("Each station needs both crew and supplies. Coverage considers staffing, spending and any strain carried over from the previous day. The least covered station can drag down guest mood.")
            Text("Incident costs and effects are quoted when the watch opens. Resolve the incident to record the expense, then close the day to apply your plan. Review the log to trace each change.")
            Text("On the ship").font(.headline)
            Text("Drag to orbit and pinch to zoom. Tap a deck or its name to try a change. Apply plan saves both figures together. Cancel returns to the full ship. Orange markers indicate a call or low coverage.")
            Link("Privacy policy", destination: WakePublication.privacy)
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                .font(.footnote.monospaced()).foregroundStyle(WakeInk.muted)
        }
        .navigationTitle("About").navigationBarTitleDisplayMode(.inline).foregroundStyle(WakeInk.navy)
    }
}
