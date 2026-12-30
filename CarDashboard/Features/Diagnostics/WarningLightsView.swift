import SwiftUI

struct WarningLightsView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        let generated = session.activeAlarms.filter { !$0.isSensor }
        List {
            Section {
                if session.activeAlarms.isEmpty {
                    Text("No active warnings reported").foregroundStyle(.secondary)
                }
                ForEach(generated) { alarm in
                    NavigationLink {
                        if alarm.isMaintenance {
                            MaintenanceView()
                        } else if let metric = alarm.metric {
                            ReadingDetail(metric: metric)
                        }
                    } label: {
                        Label {
                            Text(alarm.sign.name)
                        } icon: {
                            Image(systemName: alarm.sign.symbol)
                                .foregroundStyle(alarm.sign.level.color ?? .orange)
                        }
                    }
                }
            } header: {
                SourceLabel().textCase(nil)
            }
            if !session.sensorAlarms.isEmpty {
                Section("Vehicle Indicators") {
                    ForEach(session.sensorAlarms) { alarm in
                        let on = session.sensorState(alarm)
                        let active = session.activeAlarms.contains(alarm)
                        LabeledContent {
                            Text(
                                on.map { $0 ? "On" : "Off" } ?? (active ? "Last on" : "Unavailable")
                            )
                            .foregroundStyle(
                                active ? alarm.sign.level.color ?? .orange : .secondary)
                        } label: {
                            Label(alarm.sign.name, systemImage: alarm.sign.symbol)
                        }
                    }
                }
            }
        }
        .navigationTitle("Warnings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
