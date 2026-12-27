import SwiftUI
import UserNotifications

struct AlertsView: View {
    @Environment(VehicleSession.self) private var session
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var status: UNAuthorizationStatus?
    @State private var failed = false

    var body: some View {
        @Bindable var session = session
        let units = session.units
        Form {
            Section {
                if status == .notDetermined {
                    Button("Allow Notifications") {
                        Task {
                            do {
                                _ = try await UNUserNotificationCenter.current()
                                    .requestAuthorization(options: [.alert, .sound])
                                await refresh()
                            } catch { failed = true }
                        }
                    }
                } else if status == .denied {
                    Button("Open Notification Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            openURL(url)
                        }
                    }
                }
                Picker(selection: $session.preferences.alerts.fuelPercent) {
                    Text("Off").tag(nil as Int?)
                    ForEach([5, 10, 15, 20, 25], id: \.self) { level in
                        Text("\(level)%").tag(Optional(level))
                    }
                } label: {
                    Label("Low Fuel", systemImage: "fuelpump")
                }
                Toggle(isOn: $session.preferences.alerts.checkEngine) {
                    Label("Check Engine", systemImage: VehicleWarning.engine.symbol)
                }
            } footer: {
                Text(
                    "Choose alerts for real connections. Notifications require permission. Low fuel triggers at or below the selected level."
                )
            }

            Section {
                Picker(selection: $session.preferences.alerts.coolantCelsius) {
                    Text("Off").tag(nil as Int?)
                    ForEach(90...125, id: \.self) { degrees in
                        Text(Metric.coolant.format(Double(degrees), units, includingUnit: true))
                            .tag(Optional(degrees))
                    }
                } label: {
                    Label("High Coolant Temperature", systemImage: Metric.coolant.symbol)
                }
                .pickerStyle(.navigationLink)
            } footer: {
                Text("Choose a temperature for your vehicle. The alert triggers at or above it.")
            }

            Section {
                Picker(selection: $session.preferences.alerts.pressureKPa) {
                    Text("Off").tag(nil as Double?)
                    ForEach(pressureOptions, id: \.self) { pressure in
                        Text(Metric.tirePressure.format(pressure, units, includingUnit: true))
                            .tag(Optional(pressure))
                    }
                } label: {
                    Label("Low Tire Pressure", systemImage: Metric.tirePressure.symbol)
                }
                .pickerStyle(.navigationLink)
            } footer: {
                Text(
                    "Use the cold pressure on your driver’s door placard as a reference. Alerts use the lowest available reading from a parked scan. Tires aren’t monitored continuously."
                )
            }

            Section {
                Text(
                    "Alerts use the latest readings received from the adapter. Background updates can be delayed. Always follow your vehicle’s instruments."
                )
                .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Alerts")
        .task(id: phase) {
            if phase == .active
                && ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1"
            {
                await refresh()
            }
        }
        .alert("Couldn’t request notifications", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
    }

    private var pressureOptions: [Double] {
        var values =
            session.units.usesPSI
            ? (15...50).map { Double($0) * 6.894757 }
            : (20...70).map { Double($0 * 5) }
        if let saved = session.preferences.alerts.pressureKPa, !values.contains(saved) {
            values.append(saved)
        }
        return values.sorted()
    }

    private func refresh() async {
        status = await AlertNotifications.shared.refresh()
    }
}
