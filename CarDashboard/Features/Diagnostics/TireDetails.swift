import SwiftUI

struct TireDetails: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        let units = session.units
        Section {
            if let sample = session.displayedTires {
                TireDiagram(
                    sample: sample, units: units, color: session.preferences.color.tint,
                    lowLimit: session.alerts.pressureKPa
                )
                .frame(height: 220)
                .padding(.vertical, 8)
                LabeledContent("Last reading") {
                    Text(sample.date, format: .dateTime.month().day().hour().minute())
                }
            } else {
                Text("No tire readings").foregroundStyle(.secondary)
            }
            if session.state == .live && session.offers(.tirePressure) {
                if session.tireScan == .reading || session.tireScan == .requested {
                    HStack {
                        ProgressView()
                        Text("Reading tires…")
                    }
                } else {
                    Button("Read Tires", systemImage: "arrow.clockwise") { session.requestTires() }
                        .disabled(!session.canReadTires)
                }
            }
        } header: {
            HStack {
                SourceLabel()
                Spacer()
                Text(units.pressure.rawValue)
            }
            .textCase(nil)
        } footer: {
            if !session.offers(.tirePressure) {
                Text("Tire pressure requires a compatible vehicle and adapter.")
            } else if session.state == .live {
                if case .unavailable(let issue) = session.tireScan {
                    Text(issue.rawValue)
                } else if let sample = session.tires, sample.pressures.count < 4 {
                    Text("Some sensors haven’t reported yet. Try again in a minute while parked.")
                } else {
                    Text(
                        "Readings are saved while parked. Reading tires briefly pauses engine data."
                    )
                }
            }
        }
        if let saved = session.savedVehicle, !saved.vehicle.profile.wheels.isEmpty {
            let wheels = saved.vehicle.profile.wheels
            Section {
                Picker(
                    "Wheel Size",
                    selection: Binding(
                        get: { saved.tireTarget }, set: { session.setTireTarget($0, for: saved) })
                ) {
                    Text("Not set").tag(SavedVehicle.TireTarget.unset)
                    ForEach(wheels) { wheel in
                        Text("\(wheel.inches)″ · \(wheel.tireSize)")
                            .tag(SavedVehicle.TireTarget.wheel(wheel.inches))
                    }
                    Section("Use Door Label") {
                        ForEach(Set(wheels.map(\.coldPSI)).sorted(), id: \.self) { psi in
                            Text("Manual · \(session.tireTargetLabel(psi))").tag(
                                SavedVehicle.TireTarget.manual(psi))
                        }
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("wheelSize")
                if let psi = saved.targetPSI {
                    LabeledContent("Cold Tire Pressure", value: session.tireTargetLabel(psi))
                }
            } footer: {
                Text(
                    "Choose the factory wheel size. If the driver’s door label lists a different pressure, use that value."
                )
            }
        }
        if session.displayedTires != nil || session.savedVehicle?.tireOrder != nil {
            Section {
                NavigationLink {
                    TireAssignment(sample: session.displayedTires, saved: session.savedVehicle)
                        .id(session.savedVehicle?.key)
                } label: {
                    LabeledContent(
                        "Wheel Positions",
                        value: session.displayedTires?.order == nil
                            && session.savedVehicle?.tireOrder == nil ? "Not set" : "Assigned")
                }
                .accessibilityIdentifier("wheelPositions")
            }
        }
    }
}

private struct TireAssignment: View {
    @Environment(VehicleSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var order: [Int]
    let sample: TireSample?
    let saved: SavedVehicle?
    private let sensorIDs: [Int]

    init(sample: TireSample?, saved: SavedVehicle?) {
        self.sample = sample
        self.saved = saved
        let assigned = saved?.tireOrder ?? sample?.order ?? []
        let slots = sample?.sensors.map(\.id) ?? saved?.tireSensorIDs ?? []
        sensorIDs = slots
        _order = State(
            initialValue: TireSample.corners.indices.map { index in
                guard assigned.indices.contains(index), slots.contains(assigned[index]) else {
                    return 0
                }
                return assigned[index]
            })
    }

    var body: some View {
        let pressure = session.units.pressure
        Form {
            Section {
                ForEach(TireSample.corners.indices, id: \.self) { index in
                    Picker(TireSample.corners[index], selection: $order[index]) {
                        Text("Unassigned").tag(0)
                        ForEach(sensorIDs, id: \.self) { id in
                            if let sensor = sample?.sensors.first(where: { $0.id == id }),
                                sensor.kPa != nil
                            {
                                Text(
                                    "Sensor \(id) · \(sensor.pressure(pressure)) \(pressure.rawValue)"
                                ).tag(id)
                            } else {
                                Text("Sensor \(id)").tag(id)
                            }
                        }
                    }
                    .disabled(!canEdit)
                }
            } header: {
                if let saved {
                    Text("\(saved.vehicle.name) · VIN ending in \(saved.suffix)").privacySensitive()
                }
            } footer: {
                if let sample {
                    Text(
                        "Last reading \(sample.date.formatted(date: .abbreviated, time: .shortened))"
                    )
                }
                if !canEdit {
                    Text("Park to change wheel positions.")
                } else {
                    Text(
                        "Assign each wheel a different sensor. Check the positions again after rotating or replacing tires."
                    )
                }
            }
            if saved?.tireOrder != nil || sample?.order != nil {
                Button("Use Sensor Numbers") { save(nil) }
                    .disabled(!canEdit)
            }
        }
        .navigationTitle("Wheel Positions")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(order) }
                    .disabled(
                        !canEdit || Set(order).count != 4 || !order.allSatisfy(sensorIDs.contains))
            }
        }
    }

    private var canEdit: Bool { session.canEditTireOrder(for: saved) }

    private func save(_ order: [Int]?) {
        session.setTireOrder(order, for: saved)
        dismiss()
    }
}
