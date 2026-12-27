import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.locale) private var locale
    @State private var session: VehicleSession
    @State private var tab = Page.dashboard

    private enum Page { case dashboard, diagnostics, settings }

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
        _session = State(
            initialValue: VehicleSession(
                snapshotURL: VehicleSnapshot.file, historyStore: VehicleHistory.localStore))
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Dashboard", systemImage: "gauge.with.dots.needle.67percent", value: Page.dashboard)
            {
                Dashboard()
            }
            Tab("Diagnostics", systemImage: "list.bullet.rectangle", value: Page.diagnostics) {
                DiagnosticsView()
            }
            Tab("Settings", systemImage: "gearshape", value: Page.settings) {
                SettingsView()
            }
        }
        .environment(session)
        .preferredColorScheme(session.preferences.appearance.scheme)
        .onChange(of: locale) { session.refreshUnits(for: locale) }
        .onChange(of: phase, initial: true) {
            if phase == .active { session.activate() }
            if phase == .background { session.suspend() }
        }
        .onChange(of: keepsDisplayOn, initial: true) {
            UIApplication.shared.isIdleTimerDisabled = keepsDisplayOn
        }
    }

    private var keepsDisplayOn: Bool {
        phase == .active && tab == .dashboard && session.preferences.keepAwake
            && (session.state == .live || session.state == .simulation)
    }
}

extension Appearance {
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension DialColor {
    var tint: Color {
        switch self {
        case .blue: .blue
        case .cyan: .cyan
        case .teal: .teal
        case .green: .green
        case .indigo: .indigo
        case .pink: .pink
        case .red: .red
        case .mint: .mint
        case .purple: .purple
        case .orange: .orange
        }
    }

    var highlight: Color {
        switch self {
        case .blue: .cyan
        case .cyan: .mint
        case .teal: .cyan
        case .green: .mint
        case .indigo: .blue
        case .pink: .purple
        case .red: .orange
        case .mint: .green
        case .purple: .pink
        case .orange: .yellow
        }
    }
}

#Preview {
    ContentView()
}
