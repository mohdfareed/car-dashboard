import SwiftUI

struct WarningLightsView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        let active = session.activeAlarms
        List {
            Section {
                if active.isEmpty {
                    Text("No active alarms reported").foregroundStyle(.secondary)
                } else {
                    ForEach(active) { alarm in
                        NavigationLink {
                            if alarm == .engine {
                                TroubleCodesView()
                            } else if alarm.isMaintenance {
                                MaintenanceView()
                            } else if let metric = alarm.metric {
                                ReadingDetail(metric: metric)
                            } else {
                                sensorList
                            }
                        } label: {
                            Label {
                                VStack(alignment: .leading) {
                                    Text(alarm.sign.name)
                                    Text(
                                        alarm.isSensor && session.sensorState(alarm) == nil
                                            ? "Last reported on · reading unavailable"
                                            : alarm.isSensor ? "Sensor alarm" : "Generated alarm"
                                    )
                                    .font(.subheadline).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: alarm.sign.symbol)
                                    .foregroundStyle(alarm.sign.level.color ?? .orange)
                            }
                        }
                    }
                }
            } header: {
                SourceLabel().textCase(nil)
            } footer: {
                Text(
                    "Missing readings don’t mean an alarm is off. Follow the vehicle’s instruments."
                )
            }
            sensorSection
            Section {
                ForEach(VehicleAlert.allCases.filter { $0.metric != nil }) { alarm in
                    LabeledContent {
                        Text(session.limitDescription(alarm) ?? "Unavailable")
                    } label: {
                        Label(alarm.sign.name, systemImage: alarm.sign.symbol)
                    }
                }
                NavigationLink("Maintenance") { MaintenanceView() }
            } header: {
                Text("Generated Alarm Limits")
            }
            NavigationLink("Alarm Settings") { AlertsView() }
        }
        .navigationTitle("Alarms")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var sensorList: some View {
        List { sensorSection }.navigationTitle("Sensor Alarms")
    }

    private var sensorSection: some View {
        Section("Sensor Alarms") {
            ForEach(VehicleAlert.allCases.filter(\.isSensor)) { alarm in
                if alarm == .engine
                    || (session.offersWarningLights
                        && (alarm != .airbag || session.source == .simulation))
                {
                    let on = session.sensorState(alarm)
                    LabeledContent {
                        Text(on.map { $0 ? "On" : "Off" } ?? "Unavailable")
                            .foregroundStyle(
                                on == true ? alarm.sign.level.color ?? .orange : .secondary)
                    } label: {
                        Label(alarm.sign.name, systemImage: alarm.sign.symbol)
                    }
                }
            }
        }
    }
}

extension VehicleSession {
    func limitDescription(_ alarm: VehicleAlert) -> String? {
        guard let metric = alarm.metric else { return nil }
        func value(_ reading: Double) -> String {
            metric.format(reading, units, includingUnit: true)
        }
        if state == .live {
            if !offers(metric) || (!metric.isVehicleSpecific && !supported.contains(metric)) {
                return "Unavailable for this vehicle"
            }
            if alarm == .voltage && !supported.contains(.rpm) { return "Requires engine speed" }
        }
        switch alarm {
        case .fuel: return alerts.fuelPercent.map { "\($0)% or less" } ?? "Choose a limit"
        case .coolant: return alerts.coolantCelsius.map { value(Double($0)) } ?? "Choose a limit"
        case .oil: return alerts.oilCelsius.map { value(Double($0)) } ?? "Choose a limit"
        case .transmission:
            return alerts.transmissionCelsius.map { value(Double($0)) } ?? "Choose a limit"
        case .voltage:
            guard let range = alerts.voltage else { return "Needs a supported profile" }
            return "Outside \(value(range.lowerBound)) – \(value(range.upperBound))"
        case .pressure:
            if state == .simulation { return "Sample tire readings" }
            return alerts.pressureKPa.map { "Below \(value($0)) when parked" }
                ?? "Confirm cold pressure in Vehicle Information"
        default: return nil
        }
    }
}
