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
                LabeledContent(session.tires == nil ? "Saved reading" : "Last reading") {
                    Text(sample.date, format: .dateTime.month().day().hour().minute())
                }
            } else {
                Text("No tire readings").foregroundStyle(.secondary)
            }
            if session.source == .obd && session.offers(.tirePressure) {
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
                Text(units.usesPSI ? "psi" : "kPa")
            }
            .textCase(nil)
        } footer: {
            if !session.offers(.tirePressure) {
                Text("Tire pressure requires a compatible vehicle and adapter.")
            } else if session.source == .obd {
                if session.tireScan == .unavailable {
                    Text("No new pressures returned. This car may not support the tire request.")
                } else {
                    Text(
                        "Readings are saved while parked. Reading tires briefly pauses engine data."
                    )
                }
            }
        }
        if let sample = session.tires {
            Section {
                NavigationLink {
                    TireAssignment(sample: sample)
                } label: {
                    Label("Wheel Positions", systemImage: "arrow.left.arrow.right")
                }
                .disabled(session.source == .obd && !session.canReadTires)
                .accessibilityIdentifier("wheelPositions")
            } footer: {
                Text(
                    "Match the numbered sensors to the wheels while parked. Check the assignments after rotating or replacing tires."
                )
            }
        }
    }
}

private struct TireAssignment: View {
    @Environment(VehicleSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var order: [Int]
    let sample: TireSample

    init(sample: TireSample) {
        self.sample = sample
        _order = State(initialValue: sample.wheels?.map(\.id) ?? [0, 0, 0, 0])
    }

    var body: some View {
        let psi = session.units.usesPSI
        Form {
            Section {
                ForEach(TireSample.corners.indices, id: \.self) { index in
                    Picker(TireSample.corners[index], selection: $order[index]) {
                        Text("Unassigned").tag(0)
                        ForEach(sample.sensors) { sensor in
                            Text(
                                "Sensor \(sensor.id) · \(sensor.pressure(psi: psi)) \(psi ? "psi" : "kPa")"
                            )
                            .tag(sensor.id)
                        }
                    }
                }
            } footer: {
                Text(
                    "Assign each wheel a different sensor. If you’re unsure, keep the numbered list until you can verify the positions."
                )
            }
            if sample.wheels != nil {
                Button("Use Sensor Numbers") { save(nil) }
                    .disabled(!canEdit)
            }
        }
        .navigationTitle("Wheel Positions")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(order) }
                    .disabled(!canEdit || order.contains(0) || Set(order).count != 4)
            }
        }
    }

    private var canEdit: Bool {
        session.tires != nil && (session.source == .simulation || session.canReadTires)
    }

    private func save(_ order: [Int]?) {
        session.setTireOrder(order)
        dismiss()
    }
}
