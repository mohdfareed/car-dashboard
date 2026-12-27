import SwiftUI

struct ConnectionView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        Form {
            Section {
                if session.source == .obd {
                    Picker(
                        "Vehicle",
                        selection: Binding(get: { session.vehicle }, set: session.selectVehicle)
                    ) {
                        ForEach(Vehicle.allCases, id: \.self) { vehicle in
                            Text(
                                vehicle == .generic ? "Generic OBD-II" : "2010 Toyota Camry V6 (US)"
                            ).tag(vehicle)
                        }
                    }
                } else {
                    LabeledContent("Vehicle", value: session.vehicle.name)
                }
                Text(session.vehicle.details).foregroundStyle(.secondary)
                if let capacity = session.vehicle.tankLiters {
                    LabeledContent(
                        "Fuel tank",
                        value: session.preferences.units == .us
                            ? "18.5 US gal" : "\(Int(capacity)) L")
                }
            }
            if session.source == .simulation {
                Section("Simulation") {
                    Button("End Simulation", systemImage: "stop.circle") {
                        session.select(.obd)
                    }
                    .accessibilityIdentifier("endSimulation")
                    Picker(
                        "Drive",
                        selection: Binding(
                            get: { session.preferences.drive }, set: session.setDrive)
                    ) {
                        ForEach(Drive.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    Toggle(
                        "Simulate Check Engine Light",
                        isOn: Binding(
                            get: { session.simulatedFault }, set: session.setSimulatedFault)
                    )
                    .accessibilityIdentifier("simulateFault")
                }
            } else {
                adapterSection
            }
        }
        .navigationTitle("Vehicle")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var adapterSection: some View {
        Section {
            LabeledContent("OBDLink CX") { SourceLabel() }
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
                if session.state == .offline && !session.adapter.scanning {
                    Button("Try Again") { session.scanForAdapters() }
                        .accessibilityIdentifier("retryConnection")
                }
                Button("Try Simulation") { session.select(.simulation) }
            }
            if session.adapterID != nil {
                Button("Forget Adapter", role: .destructive) { session.forgetAdapter() }
            }
        } header: {
            Text("Adapter")
        } footer: {
            Text(
                "While parked, turn on the ignition and select your CX once. Accept pairing within five minutes of powering it on. Car Dashboard reconnects while open and only reads vehicle data."
            )
        }
    }
}
