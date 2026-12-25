import SwiftUI

@main
struct WakeLedgerApp: App {
    @StateObject private var ledger: WakeLedgerStore
    @StateObject private var coordinator = WakeCoordinator()
    @StateObject private var library = MeridiaLibrary()
    @StateObject private var harbor: HarborShelfModel
    private let defaults: UserDefaults

    init() {
        var preferences = UserDefaults.standard
        var root: URL?
        #if DEBUG
        // Every UI run gets a separate preference suite and archive. A relaunch reuses its run ID.
        if let run = ProcessInfo.processInfo.environment["WAKE_TEST_RUN"].flatMap(UUID.init(uuidString:)),
           let suite = UserDefaults(suiteName: "Wake.UI." + run.uuidString) {
            preferences = suite
            root = FileManager.default.temporaryDirectory.appendingPathComponent("WakeUI/" + run.uuidString)
        }
        #endif
        defaults = preferences
        _harbor = StateObject(wrappedValue: HarborShelfModel(storage: preferences))
        _ledger = StateObject(wrappedValue: WakeLedgerStore(defaults: preferences, archiveURL: root))
    }

    var body: some Scene {
        WindowGroup {
            KeelPortalShell(loader: WakeDepartureScreen()) {
                ContentView()
                    .environmentObject(ledger)
                    .environmentObject(coordinator)
                    .environmentObject(library)
                    .environmentObject(harbor)
                    .task { await harbor.observeConnectivity() }
            }
            .environmentObject(ledger)
            .environmentObject(coordinator)
            .environmentObject(library)
            .environmentObject(harbor)
            .defaultAppStorage(defaults)
            .environment(\.locale, Locale(identifier: "en_US"))
            .tint(WakeInk.orange)
            .preferredColorScheme(.dark)
        }
    }
}
