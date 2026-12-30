import SwiftUI

struct VehicleInformationView: View {
    @Environment(VehicleSession.self) private var session
    @State private var removing: SavedVehicle?

    var body: some View {
        let info = session.identity
        let saved = session.savedVehicle
        Section {
            if session.isSimulation || saved != nil && session.state != .live {
                LabeledContent("Model", value: session.vehicle.profile.pickerTitle)
            } else {
                Picker(
                    "Model",
                    selection: Binding(get: { session.vehicle }, set: session.selectVehicle)
                ) {
                    ForEach(Vehicle.profiles, id: \.self) { vehicle in
                        Text(vehicle.profile.pickerTitle).tag(vehicle)
                    }
                }
            }
            if session.isSimulation || info.vin != nil || saved != nil {
                LabeledContent("VIN") {
                    Text(info.vin?.value ?? "•••••••••••••\(saved?.suffix ?? "0001")")
                        .monospaced()
                        .textSelection(.enabled)
                        .privacySensitive()
                }
                .accessibilityIdentifier("vehicleVIN")
            }
            if let capacity = session.vehicle.tankLiters {
                let volume = capacity / session.units.litersPerFuelUnit
                let unit = Metric.fuelRemaining.unit(session.units)
                LabeledContent(
                    "Fuel tank",
                    value: "\(volume.formatted(.number.precision(.fractionLength(0...1)))) \(unit)")
            }
        } header: {
            Text("Details")
        } footer: {
            if !session.isSimulation && session.history.unavailable {
                Text("Vehicle history is unavailable. Live readings still work.")
            } else if session.state == .live && info.vin == nil {
                Text("Without a verified VIN, this drive stays separate from saved cars.")
            } else if !session.isSimulation && saved == nil {
                Text("The model is detected at connection when possible.")
            }
        }
        if let saved {
            Section("History") {
                if let date = session.lastSeen {
                    LabeledContent("Last seen") {
                        Text(date, format: .dateTime.year().month().day().hour().minute())
                    }
                }
                let distance = session.estimate.distance
                let fuel = session.estimate.fuel
                LabeledContent("Distance sampled") {
                    AnimatedValue(
                        Metric.tripDistance.format(distance, session.units, includingUnit: true),
                        value: distance)
                }
                if distance >= 0.1 && fuel >= 0.005 {
                    let average = 100 * fuel / distance
                    LabeledContent("Average economy") {
                        AnimatedValue(
                            Metric.economy.format(average, session.units, includingUnit: true),
                            value: average)
                    }
                }
            }
            .id(saved.key)
        }
        if info.computer != nil || !info.calibrations.isEmpty || !info.verificationNumbers.isEmpty {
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
            }.textSelection(.enabled)
        }
        if let saved {
            Button("Forget Vehicle", role: .destructive) { removing = saved }
                .confirmationDialog(
                    "Forget vehicle ending in \(saved.suffix)?",
                    isPresented: Binding(
                        get: { removing === saved }, set: { if !$0 { removing = nil } }),
                    titleVisibility: .visible, presenting: removing
                ) { vehicle in
                    Button("Forget Vehicle", role: .destructive) { session.forgetVehicle(vehicle) }
                } message: { _ in
                    Text(
                        "Deletes this car’s readings, driving average, dashboard, alarms, wheel positions and reminders."
                    )
                }
        }
    }
}
