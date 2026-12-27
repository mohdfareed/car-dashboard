import SwiftUI

@main
struct CarDashboardApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var session: VehicleSession

    init() {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITesting") {
                let suite = "CarDashboard.UITests"
                let defaults = UserDefaults(suiteName: suite)!
                defaults.removePersistentDomain(forName: suite)
                _session = State(
                    initialValue: VehicleSession(defaults: defaults, source: .simulation))
                return
            }
        #endif
        let session = VehicleSession(
            snapshotURL: VehicleSnapshot.file, historyStore: VehicleHistory.localStore)
        _session = State(initialValue: session)
        // Core Bluetooth can launch the app before there is a visible window.
        session.restoreConnection()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(session)
        }
        .onChange(of: phase, initial: true) {
            if phase == .active { session.activate() }
            if phase == .background { session.suspend() }
        }
    }
}
