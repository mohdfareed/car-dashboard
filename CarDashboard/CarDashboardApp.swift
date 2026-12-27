import SwiftUI
import UserNotifications

@main
struct CarDashboardApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var session: VehicleSession

    init() {
        #if DEBUG
            let preview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
            if preview || ProcessInfo.processInfo.arguments.contains("-UITesting") {
                let suite = preview ? "CarDashboard.Preview" : "CarDashboard.UITests"
                let defaults = UserDefaults(suiteName: suite)!
                defaults.removePersistentDomain(forName: suite)
                _session = State(
                    initialValue: VehicleSession(defaults: defaults, source: .simulation))
                return
            }
        #endif
        UNUserNotificationCenter.current().delegate = AlertNotifications.shared
        let session = VehicleSession(
            snapshotURL: VehicleSnapshot.file, historyStore: VehicleHistory.localStore,
            notifications: AlertNotifications.shared)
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
