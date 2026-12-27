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
        let profile = session.vehicle.profile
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
                Toggle(isOn: $session.preferences.alerts.lowFuel) {
                    alertLabel(
                        "Low Fuel", symbol: "fuelpump",
                        detail: profile.lowFuelPercent.map { "\($0)% or less" })
                }
                Toggle(isOn: $session.preferences.alerts.checkEngine) {
                    alertLabel(
                        "Check Engine", symbol: VehicleWarning.engine.symbol,
                        detail: "When the car reports the light is on")
                }
                Toggle(isOn: $session.preferences.alerts.highCoolant) {
                    alertLabel(
                        "High Coolant Temperature", symbol: Metric.coolant.symbol,
                        detail: profile.highCoolantCelsius.map { degrees in
                            let limit = Metric.coolant.format(
                                Double(degrees), session.units, includingUnit: true)
                            return "Early warning at \(limit) or above"
                        })
                }
                Toggle(isOn: $session.preferences.alerts.lowPressure) {
                    alertLabel(
                        "Low Tire Pressure", symbol: Metric.tirePressure.symbol,
                        detail: pressureDetail)
                }
            } footer: {
                Text(
                    "Your choices apply to real connections. Limits follow the vehicle profile. Notifications require permission."
                )
            }

            if session.source == .obd {
                Section {
                    NavigationLink("Vehicle Information") {
                        VehicleInformationView()
                    }
                } footer: {
                    Text(
                        "Confirm the cold pressure on the driver’s door label for each saved car. Tire alerts use parked scans only."
                    )
                }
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

    private var pressureDetail: String? {
        let profile = session.vehicle.profile
        guard !profile.coldTirePressuresPSI.isEmpty else { return nil }
        guard session.source == .obd else { return "Requires a saved vehicle" }
        guard session.offers(.tirePressure) else { return "Tire scans unavailable" }
        guard let saved = session.savedVehicle else { return "Requires a verified VIN" }
        guard let limit = profile.coldTireKPa(saved.coldTirePSI) else {
            return "Confirm cold pressure in Vehicle Information"
        }
        let pressure = Metric.tirePressure.format(limit, session.units, includingUnit: true)
        return "Below \(pressure) when parked"
    }

    private func alertLabel(_ title: String, symbol: String, detail: String?) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Text(detail ?? "Requires a supported vehicle profile")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol)
        }
    }

    private func refresh() async {
        status = await AlertNotifications.shared.refresh()
    }
}
