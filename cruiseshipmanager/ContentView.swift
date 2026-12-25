import SwiftUI
import StoreKit

enum WakeTab: Hashable { case bridge, departments, logbook, settings }
enum WakeOverlay: String, Identifiable {
    case passages, incident, tutorial
    var id: String { rawValue }
}

@MainActor
final class WakeCoordinator: ObservableObject {
    @Published var tab: WakeTab = .bridge
    @Published var overlay: WakeOverlay?
    @Published var station: WakeDepartment?
    @Published var resetSerial = 0

    func show(_ destination: WakeOverlay) { overlay = destination }
    func open(_ destination: WakeTab) { tab = destination }
    func focus(_ department: WakeDepartment?) { station = department }
    func overview() { station = nil; resetSerial += 1 }
}

struct ContentView: View {
    @EnvironmentObject private var coordinator: WakeCoordinator
    @EnvironmentObject private var ledger: WakeLedgerStore
    @EnvironmentObject private var library: MeridiaLibrary
    @Environment(\.requestReview) private var requestReview
    @AppStorage("wakeLedger.didReadBriefing") private var didReadBriefing = false
    @AppStorage("wake.sound") private var sound = false
    @AppStorage("wake.reviewedVersion") private var reviewVersion = ""
    @State private var reviewCandidate: UUID?

    var body: some View {
        Group {
            if !didReadBriefing {
                WakeBriefingBook { didReadBriefing = true }
            } else {
                TabView(selection: $coordinator.tab) {
                    NavigationStack { WakeBridgeScreen() }
                        .tabItem { Label("Bridge", systemImage: "ferry.fill") }.tag(WakeTab.bridge)
                    NavigationStack { WakeDepartmentsScreen() }.id(ledger.active.id.uuidString + "stations")
                        .tabItem { Label("Departments", systemImage: "square.grid.2x2") }.tag(WakeTab.departments)
                    NavigationStack { WakeLogbookScreen() }.id(ledger.active.id.uuidString + "journal")
                        .tabItem { Label("Logbook", systemImage: "book.pages") }.tag(WakeTab.logbook)
                    NavigationStack { WakeSettingsScreen() }
                        .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }.tag(WakeTab.settings)
                }
                .toolbarBackground(WakeInk.paper, for: .tabBar)
                .sheet(item: $coordinator.overlay) { sheet in
                    switch sheet {
                    case .passages: NavigationStack { WakeVoyagesScreen(isModal: true) }
                    case .incident: NavigationStack { WakeIncidentScreen(isModal: true) }
                    case .tutorial: WakeBriefingBook { coordinator.overlay = nil }
                    }
                }
                .onChange(of: ledger.active) { old, new in
                    if old.id != new.id {
                        coordinator.overview()
                        reviewCandidate = nil
                    } else {
                        if !old.isComplete && new.isComplete { reviewCandidate = new.id }
                        if sound && old.history.count < new.history.count { Task { await WakeChime.shared.play() } }
                    }
                }
                .onChange(of: coordinator.tab) { _, tab in
                    if tab == .logbook, reviewCandidate == ledger.active.id, ledger.active.isComplete {
                        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
                        if version != reviewVersion {
                            reviewVersion = version
                            #if !targetEnvironment(simulator)
                            requestReview()
                            #endif
                        }
                        reviewCandidate = nil
                    }
                }
            }
        }
        .task { await library.prepare() }
    }
}
