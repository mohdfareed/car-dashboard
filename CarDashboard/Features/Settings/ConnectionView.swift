import SwiftUI

struct ConnectionView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        @Bindable var session = session
        Form {
            Section {
                if session.source == .obd {
                    Picker(
                        "Profile",
                        selection: Binding(get: { session.vehicle }, set: session.selectVehicle)
                    ) {
                        ForEach(Vehicle.allCases, id: \.self) { vehicle in
                            Text(vehicle.profile.pickerTitle).tag(vehicle)
                        }
                    }
                } else {
                    LabeledContent("Vehicle", value: session.vehicle.name)
                }
                Text(session.vehicle.details).foregroundStyle(.secondary)
                if let capacity = session.vehicle.tankLiters {
                    let volume = capacity / session.units.litersPerFuelUnit
                    let unit = session.units.system == .us ? "US gal" : "L"
                    LabeledContent(
                        "Fuel tank",
                        value:
                            "\(volume.formatted(.number.precision(.fractionLength(0...1)))) \(unit)"
                    )
                }
                NavigationLink("Vehicle Information") {
                    VehicleInformationView()
                }
                .accessibilityIdentifier("vehicleInformation")
            } footer: {
                if session.source == .obd {
                    if let vin = session.identity.vin {
                        Text(
                            vin.vehicle == session.vehicle
                                ? "Profile identified from the VIN."
                                : session.vehicle == .generic
                                    ? "Using standard readings for this vehicle."
                                    : "Using the profile you chose for this vehicle.")
                    } else {
                        Text(
                            "The app checks the VIN when you connect. If it’s unavailable, it uses the profile selected here."
                        )
                    }
                }
            }
            if session.source == .simulation {
                Section("Simulation") {
                    Button("End Simulation", systemImage: "stop.circle") {
                        session.select(.obd)
                    }
                    .accessibilityIdentifier("endSimulation")
                    Picker("Drive", selection: $session.preferences.drive) {
                        ForEach(Drive.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    Toggle(
                        "Simulate Check Engine Light",
                        isOn: Binding(
                            get: { session.simulatedFault }, set: session.setSimulatedFault)
                    )
                    .accessibilityIdentifier("simulateFault")
                    Toggle(
                        "Simulate Warning Lights",
                        isOn: Binding(
                            get: { session.simulatedWarnings }, set: session.setSimulatedWarnings)
                    )
                    .accessibilityIdentifier("simulateWarnings")
                    Toggle(
                        "Simulate Generated Alarms",
                        isOn: Binding(
                            get: { session.simulatedGenerated },
                            set: session.simulateGeneratedAlarms)
                    )
                    .accessibilityIdentifier("simulateGenerated")
                }
            } else {
                adapterSection
            }
        }
        .navigationTitle("Vehicle")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var adapterSection: some View {
        @Bindable var session = session
        return Section {
            LabeledContent(session.adapter.name) { SourceLabel() }
            if let issue = session.issue {
                Text(issue.localizedDescription).foregroundStyle(.secondary)
            }
            if session.state == .live {
                LabeledContent("Available readings", value: session.supported.count.formatted())
            } else {
                ForEach(session.adapter.devices) { device in
                    Button {
                        session.connect(device)
                    } label: {
                        HStack {
                            Text(device.name)
                            Spacer()
                            Text("Connect")
                        }
                    }
                }
                if session.issue == .unauthorized,
                    let settings = URL(string: UIApplication.openSettingsURLString)
                {
                    Link("Open Settings", destination: settings)
                } else if session.canRetryConnection {
                    Button("Retry Connection") { session.scanForAdapters() }
                        .accessibilityIdentifier("retryConnection")
                }
                Button("Try Simulation") { session.select(.simulation) }
                    .accessibilityIdentifier("startSimulation")
            }
            if session.adapterID != nil {
                if session.adapter.supportsBackground {
                    Toggle("Connect in Background", isOn: $session.preferences.connectInBackground)
                }
                Button("Forget Adapter", role: .destructive) { session.forgetAdapter() }
            }
        } header: {
            Text("Adapter")
        } footer: {
            if session.adapterID != nil {
                Text(
                    session.adapter.supportsBackground && session.preferences.connectInBackground
                        ? "Car Dashboard can reconnect to this adapter and continue your trip while you use other apps. Background readings stop when the engine stops responding."
                        : "Leaving Car Dashboard disconnects the adapter and ends the trip."
                )
            } else if session.issue != .unavailable {
                Text(session.adapter.pairingInstructions)
            }
        }
    }
}
