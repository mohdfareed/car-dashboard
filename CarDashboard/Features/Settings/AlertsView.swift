import SwiftUI
import UserNotifications

struct AlertsView: View {
    @Environment(VehicleSession.self) private var session
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var status: UNAuthorizationStatus?
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    AlarmLimitsView()
                } label: {
                    Label("Alarm Limits", systemImage: "slider.horizontal.3")
                }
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
            } footer: {
                Text(
                    "Switches control notifications only. Active alarms always appear on the Dashboard and Home Screen widget. Simulation never sends notifications."
                )
            }

            Section {
                ForEach(VehicleAlert.allCases.filter(\.isSensor)) { alarm in
                    if alarm != .airbag
                        && (alarm == .engine || session.offersWarningLights
                            || session.state == .offline)
                    {
                        notification(alarm)
                    }
                }
            } header: {
                Text("Sensor Alarms")
            } footer: {
                Text("Reported by the vehicle when supported. A lit indicator may be temporary.")
            }
            Section {
                ForEach(VehicleAlert.allCases.filter { $0.metric != nil }) { alarm in
                    notification(alarm)
                }
            } header: {
                Text("Generated Alarms")
            } footer: {
                Text(
                    "Calculated from available readings. Notifications can be delayed in the background. Always follow the vehicle’s instruments."
                )
            }
            Section {
                notification(.serviceSoon)
                notification(.serviceDue)
                NavigationLink("Maintenance") { MaintenanceView() }
            } header: {
                Text("Maintenance")
            } footer: {
                Text(
                    "Only monitored with a confirmed counter or a reminder you set for this vehicle."
                )
            }
        }
        .navigationTitle("Alarms")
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

    private func notification(_ alarm: VehicleAlert) -> some View {
        Toggle(
            isOn: Binding(
                get: { session.preferences.alerts[alarm] },
                set: { session.preferences.alerts[alarm] = $0 })
        ) {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(alarm.sign.name)
                    if let limit = session.limitDescription(alarm) {
                        Text(limit).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: alarm.sign.symbol)
            }
        }
        .accessibilityIdentifier("notify.\(alarm.rawValue)")
    }

    private func refresh() async {
        status = await AlertNotifications.shared.refresh()
    }
}

private struct AlarmLimitsView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        let profile = session.vehicle.profile
        Form {
            Section {
                limit(.fuel, \.fuel, values: 5...50, fallback: profile.lowFuelPercent)
                limit(.coolant, \.coolant, values: 80...130, fallback: profile.highCoolantCelsius)
                limit(.oil, \.oil, values: 80...160)
                if session.offers(.transmissionTemperature) {
                    limit(.transmission, \.transmission, values: 80...160)
                }
            } header: {
                Text(session.vehicle.name)
            } footer: {
                Text(
                    "Applies to this profile. Choose personal temperature limits only when you know the appropriate values. A limit needs a supported reading."
                )
            }
            if let range = session.alerts.voltage {
                Section {
                    voltage("Below", \.lowVoltage, value: range.lowerBound, bounds: 10...13)
                    voltage("Above", \.highVoltage, value: range.upperBound, bounds: 14...17)
                    Button("Use Profile Range") {
                        var limits = session.alarmLimits
                        limits.lowVoltage = nil
                        limits.highVoltage = nil
                        session.setLimits(limits, for: .voltage)
                    }
                } header: {
                    Text("Charging Voltage")
                } footer: {
                    Text(
                        "Uses sustained module voltage outside this range for 30 seconds with the engine running. This cannot diagnose a battery or alternator fault."
                    )
                }
            }
            if session.source == .obd {
                Section {
                    NavigationLink("Vehicle Information") { VehicleInformationView() }
                } footer: {
                    Text(
                        "Confirm the cold tire pressure on the driver’s door label for each saved vehicle. Tire readings require a parked scan."
                    )
                }
            }
        }
        .navigationTitle("Alarm Limits")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func limit(
        _ alarm: VehicleAlert, _ key: WritableKeyPath<AlarmLimits, Int?>,
        values: ClosedRange<Int>, fallback: Int? = nil
    ) -> some View {
        let metric = alarm.metric ?? .fuel
        return Picker(
            alarm.sign.name,
            selection: Binding(
                get: { session.alarmLimits[keyPath: key] },
                set: { value in
                    var limits = session.alarmLimits
                    limits[keyPath: key] = value
                    session.setLimits(limits, for: alarm)
                })
        ) {
            if let fallback {
                Text(
                    "Default (\(metric.format(Double(fallback), session.units, includingUnit: true)))"
                )
                .tag(nil as Int?)
            } else {
                Text("Not set").tag(nil as Int?)
            }
            ForEach(values, id: \.self) { number in
                Text(metric.format(Double(number), session.units, includingUnit: true)).tag(
                    Optional(number))
            }
        }.pickerStyle(.navigationLink)
    }

    private func voltage(
        _ title: String, _ key: WritableKeyPath<AlarmLimits, Double?>,
        value: Double, bounds: ClosedRange<Double>
    ) -> some View {
        Stepper(
            value: Binding(
                get: { session.alarmLimits[keyPath: key] ?? value },
                set: { next in
                    var limits = session.alarmLimits
                    limits[keyPath: key] = (next * 10).rounded() / 10
                    session.setLimits(limits, for: .voltage)
                }), in: bounds, step: 0.1
        ) {
            LabeledContent(
                title, value: Metric.voltage.format(value, session.units, includingUnit: true))
        }
    }
}
