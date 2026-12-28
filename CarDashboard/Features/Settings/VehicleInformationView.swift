import SwiftUI

struct VehicleInformationView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        let info = session.identity
        let simulation = session.source == .simulation
        Form {
            Section {
                if simulation || session.state == .live {
                    LabeledContent("VIN") {
                        Text(simulation ? "•••••••••••••0001" : info.vin?.value ?? "Unavailable")
                            .monospaced()
                            .textSelection(.enabled)
                            .privacySensitive()
                    }
                    .accessibilityIdentifier("vehicleVIN")
                    LabeledContent("Vehicle", value: session.vehicle.name)
                    if session.vehicle != .generic {
                        LabeledContent("Model", value: session.vehicle.details)
                    }
                } else {
                    Text("Connect to a vehicle to see its VIN and engine computer information.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                SourceLabel().textCase(nil)
            } footer: {
                if simulation {
                    Text("Sample information. Simulation never changes saved vehicles.")
                } else if session.state == .live && info.vin == nil {
                    Text(
                        "Without a verified VIN, readings and wheel positions stay separate from saved vehicles."
                    )
                }
            }
            if info.computer != nil || !info.calibrations.isEmpty
                || !info.verificationNumbers.isEmpty
            {
                Section("Engine Computer") {
                    if let name = info.computer { LabeledContent("Name", value: name) }
                    if !info.calibrations.isEmpty {
                        LabeledContent(
                            "Calibration ID", value: info.calibrations.joined(separator: "\n")
                        )
                        .accessibilityIdentifier("vehicleCalibration")
                    }
                    if !info.verificationNumbers.isEmpty {
                        LabeledContent(
                            "Verification number",
                            value: info.verificationNumbers.joined(separator: "\n"))
                    }
                }
                .textSelection(.enabled)
            }
            if !simulation {
                if session.history.unavailable {
                    Text("Vehicle history is unavailable. Live readings still work.")
                }
                ForEach(session.history.vehicles, id: \.key) { saved in
                    SavedVehicleSection(saved: saved)
                }
            }
        }
        .navigationTitle("Vehicle Information")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SavedVehicleSection: View {
    @Environment(VehicleSession.self) private var session
    @State private var confirming = false
    let saved: SavedVehicle

    var body: some View {
        let units = session.units
        let current = session.savedVehicle === saved
        let distance = current ? session.estimate.distance : saved.distance
        let fuel = current ? session.estimate.fuel : saved.fuel
        Section {
            LabeledContent(saved.vehicle.name, value: "VIN ending in \(saved.suffix)")
                .privacySensitive()
            if !saved.vehicle.profile.coldTirePressuresPSI.isEmpty {
                Picker(
                    "Cold Tire Pressure",
                    selection: Binding(
                        get: { saved.coldTirePSI },
                        set: { session.setColdTirePSI($0, for: saved) })
                ) {
                    Text("Not set").tag(nil as Int?)
                    ForEach(saved.vehicle.profile.coldTirePressuresPSI, id: \.self) { psi in
                        Text("\(psi) psi").tag(Optional(psi))
                    }
                }
                .pickerStyle(.menu)
            }
            LabeledContent("Distance sampled") {
                AnimatedValue(
                    Metric.tripDistance.format(distance, units, includingUnit: true),
                    value: distance)
            }
            if distance >= 0.1 && fuel >= 0.005 {
                let economy = 100 * fuel / distance
                LabeledContent("Average economy") {
                    AnimatedValue(
                        Metric.economy.format(economy, units, includingUnit: true), value: economy)
                }
            }
            if let tires = saved.lastTires {
                NavigationLink {
                    List {
                        LabeledContent("Pressure unit", value: Metric.tirePressure.unit(units))
                        TireDiagram(
                            sample: tires, units: units, color: session.preferences.color.tint
                        )
                        .frame(height: 220)
                        LabeledContent("Last reading") {
                            Text(tires.date, format: .dateTime.year().month().day().hour().minute())
                        }
                    }
                    .navigationTitle("Saved Tire Pressure")
                } label: {
                    Label("Saved Tire Pressure", systemImage: Metric.tirePressure.symbol)
                }
            }
            Button("Forget Vehicle", role: .destructive) { confirming = true }
                .confirmationDialog(
                    "Forget vehicle ending in \(saved.suffix)?", isPresented: $confirming,
                    titleVisibility: .visible
                ) {
                    Button("Forget Vehicle", role: .destructive) { session.forgetVehicle(saved) }
                } message: {
                    Text(
                        current
                            ? "This resets the trip and removes this car’s saved profile, driving average, tire settings, readings and oil reminders. The app can save it again on the next connection."
                            : "This removes the saved profile, driving average, tire settings, readings and oil reminders for this car."
                    )
                }
        } header: {
            Text(current ? "Current Vehicle History" : "Saved Vehicle")
        } footer: {
            if !saved.vehicle.profile.coldTirePressuresPSI.isEmpty {
                Text("Choose the cold pressure printed on the driver’s door label.")
            }
            Text(
                "Only distance and fuel measured together count toward the driving average. Your full VIN isn’t saved."
            )
        }
    }
}
