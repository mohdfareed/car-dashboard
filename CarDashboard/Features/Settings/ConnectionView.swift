import SwiftUI

/// Shared by the dashboard’s vehicle button and Settings.
struct ConnectionView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        Form {
            if session.isSimulation {
                simulation
            } else {
                if session.history.vehicles.count > 1, let selected = session.savedVehicle {
                    Picker(
                        "Saved Vehicle",
                        selection: Binding(
                            get: { selected.key },
                            set: { key in
                                if let car = session.history.vehicles.first(where: { $0.key == key }
                                ) {
                                    session.selectSaved(car)
                                }
                            })
                    ) {
                        ForEach(session.history.vehicles, id: \.key) { car in
                            Text("\(car.vehicle.name) · \(car.suffix)").tag(car.key)
                        }
                    }
                    .privacySensitive()
                    .disabled(!session.canSelectSaved)
                }
                connection
            }
            VehicleInformationView()
        }
        .navigationTitle("Vehicle")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var simulation: some View {
        @Bindable var session = session
        return Section {
            Button("End Simulation", systemImage: "stop.circle") { session.select(.obd) }
                .accessibilityIdentifier("endSimulation")
            Picker("Drive", selection: $session.preferences.drive) {
                ForEach(Drive.allCases, id: \.self) { Text($0.rawValue) }
            }
            Toggle(
                "Check Engine Light",
                isOn: Binding(
                    get: { session.simulatedFault }, set: session.setSimulatedFault)
            )
            .accessibilityIdentifier("simulateFault")
            Toggle(
                "Warning Lights",
                isOn: Binding(
                    get: { session.simulatedWarnings }, set: session.setSimulatedWarnings)
            )
            .accessibilityIdentifier("simulateWarnings")
            Menu {
                ForEach(session.sensorAlarms.filter { $0 != .engine }) { alarm in
                    Toggle(
                        alarm.sign.name, systemImage: alarm.sign.symbol,
                        isOn: Binding(
                            get: { session.sensorState(alarm) == true },
                            set: { session.setSimulatedLight(alarm, enabled: $0) }))
                }
            } label: {
                LabeledContent(
                    "Choose Lights",
                    value: "\(session.warningLights?.values.filter { $0 }.count ?? 0) selected")
            }
            .menuActionDismissBehavior(.disabled)
            Toggle(
                "Generated Alarms",
                isOn: Binding(
                    get: { session.simulatedGenerated }, set: session.simulateGeneratedAlarms)
            )
            .accessibilityIdentifier("simulateGenerated")
        } header: {
            Text("Simulation")
        } footer: {
            Text("Leaving the app ends the simulation. Your saved cars stay unchanged.")
        }
    }

    private var connection: some View {
        Section {
            LabeledContent(session.adapter.name, value: session.connectionTitle)
            if let issue = session.issue {
                Text(issue.localizedDescription).foregroundStyle(.secondary)
            }
            if session.state == .live {
                if session.adapter.limitedDiagnostics {
                    Button("Retry All Readings") { session.scanForAdapters() }
                }
            } else {
                ForEach(session.adapter.devices) { device in
                    Button("Connect \(device.name)") { session.connect(device) }
                }
                if session.issue == .unauthorized,
                    let settings = URL(string: UIApplication.openSettingsURLString)
                {
                    Link("Open Settings", destination: settings)
                } else if session.canRetryConnection {
                    Button("Retry Connection") { session.scanForAdapters() }
                        .accessibilityIdentifier("retryConnection")
                }
                if session.state == .offline || session.state == .connecting {
                    Button("Try Simulation") { session.select(.simulation) }
                        .accessibilityIdentifier("startSimulation")
                }
            }
            if session.adapterID != nil {
                Button("Forget Adapter", role: .destructive) { session.forgetAdapter() }
            }
        } header: {
            Text("Connection")
        } footer: {
            if session.state == .offline && session.adapterID == nil
                && session.issue != .unavailable
            {
                Text(session.adapter.pairingInstructions)
            } else if session.adapterID != nil && session.adapter.supportsBackground {
                Text("Connects automatically, including while you use other apps.")
            }
        }
    }
}
