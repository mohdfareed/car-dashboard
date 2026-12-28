import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.locale) private var locale
    @Environment(VehicleSession.self) private var session
    @State private var tab = Page.dashboard

    private enum Page { case dashboard, diagnostics, settings }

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
        .onOpenURL { url in
            if url == VehicleSnapshot.diagnosticsURL { tab = .diagnostics }
        }
        .preferredColorScheme(session.preferences.appearance.scheme)
        .task(id: fuelPriceRequest) {
            if fuelPriceRequest != nil {
                await session.fuelPrices.update(for: session)
            }
        }
        .onChange(of: locale) { session.refreshUnits(for: locale) }
        .onChange(of: keepsDisplayOn, initial: true) {
            UIApplication.shared.isIdleTimerDisabled = keepsDisplayOn
        }
    }

    private var fuelPriceRequest: Date? {
        guard phase == .active, session.preferences.localPricing != nil else { return nil }
        return session.fuelPrices.requestedAt
    }

    private var keepsDisplayOn: Bool {
        phase == .active && tab == .dashboard && session.preferences.keepAwake
            && (session.state == .live || session.state == .simulation)
    }
}

extension DialColor {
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
