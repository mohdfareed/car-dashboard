#if DEBUG
    import SwiftUI

    struct PreviewDrive<Content: View>: View {
        @State private var session: VehicleSession
        let content: Content
        let warnings: Bool

        init(warnings: Bool = false, @ViewBuilder content: () -> Content) {
            let suite = "CarDashboard.Preview.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            _session = State(initialValue: VehicleSession(defaults: defaults, source: .simulation))
            self.content = content()
            self.warnings = warnings
        }

        var body: some View {
            content
                .environment(session)
                .onAppear {
                    session.preferences.pricePerLiter = 1
                    session.activate()
                    session.setSimulatedFault(warnings)
                    session.setSimulatedWarnings(warnings)
                    session.simulateGeneratedAlarms(warnings)
                }
                .onDisappear { session.stop() }
        }
    }

    #Preview("App") {
        PreviewDrive { ContentView() }
    }

    #Preview("Dashboard · narrow") {
        PreviewDrive { Dashboard() }
            .environment(\.horizontalSizeClass, .compact)
            .frame(width: 330, height: 620)
    }

    #Preview("Dashboard · warnings") {
        PreviewDrive(warnings: true) { Dashboard() }
            .preferredColorScheme(.dark)
    }

    #Preview("Edit dashboard") {
        PreviewDrive { NavigationStack { WidgetEditor() } }
    }

    #Preview("Diagnostics") {
        PreviewDrive(warnings: true) { DiagnosticsView() }
    }

    #Preview("Reading") {
        PreviewDrive { NavigationStack { ReadingDetail(metric: .speed) } }
    }

    #Preview("Trouble codes") {
        PreviewDrive(warnings: true) { NavigationStack { TroubleCodesView() } }
    }

    #Preview("Settings") {
        PreviewDrive { SettingsView() }
    }

    #Preview("Fuel price") {
        PreviewDrive { NavigationStack { FuelPriceView() } }
    }

    #Preview("Alarm settings") {
        PreviewDrive { NavigationStack { AlertsView() } }
    }

    #Preview("Active alarms") {
        PreviewDrive(warnings: true) { NavigationStack { WarningLightsView() } }
    }

    #Preview("Maintenance") {
        PreviewDrive(warnings: true) { NavigationStack { MaintenanceView() } }
    }

    #Preview("Vehicle discovery") {
        PreviewDrive { NavigationStack { DiscoveryView() } }
    }
#endif
