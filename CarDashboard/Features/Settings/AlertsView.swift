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
                if !session.isSimulation && status == .notDetermined {
                    Button("Allow Notifications") {
                        Task {
                            do {
                                _ = try await UNUserNotificationCenter.current()
                                    .requestAuthorization(options: [.alert, .sound])
                                await refresh()
                            } catch { failed = true }
                        }
                    }
                } else if !session.isSimulation && status == .denied {
                    Button("Open Notification Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            openURL(url)
                        }
                    }
                }
            } footer: {
                Text(
                    session.isSimulation
                        ? "Simulated alarms never send notifications."
                        : "Switches control notifications. Warnings always appear on the dashboard and widget."
                )
            }
            if !session.sensorAlarms.isEmpty {
                Section("Sensor Alarms") {
                    ForEach(session.sensorAlarms) { alarm in notification(alarm) }
                }
            }
            let generated = VehicleAlert.allCases.filter { alarm in
                guard let metric = alarm.metric, session.offers(metric) else { return false }
                return alarm != .voltage || (session.offers(.rpm) && session.alerts.voltage != nil)
            }
            if !generated.isEmpty {
                Section("Generated Alarms") {
                    ForEach(generated) { alarm in notification(alarm) }
                }
            }
            Section("Maintenance") {
                notification(.serviceSoon)
                notification(.serviceDue)
            }
            AlarmLimitsView()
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
        if session.offers(.fuel) || session.offers(.coolant) || session.offers(.oil)
            || session.offers(.transmissionTemperature)
        {
            Section("Alarm Limits") {
                if session.offers(.fuel) {
                    limit(.fuel, \.fuel, values: 5...50, fallback: profile.lowFuelPercent)
                }
                if session.offers(.coolant) {
                    limit(
                        .coolant, \.coolant, values: 80...130, fallback: profile.highCoolantCelsius)
                }
                if session.offers(.oil) { limit(.oil, \.oil, values: 80...160) }
                if session.offers(.transmissionTemperature) {
                    limit(.transmission, \.transmission, values: 80...160)
                }
            }
        }
        if session.offers(.voltage), session.offers(.rpm), let range = session.alerts.voltage {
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
        }.pickerStyle(.menu)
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

extension VehicleSession {
    func limitDescription(_ alarm: VehicleAlert) -> String? {
        guard let metric = alarm.metric else { return nil }
        func value(_ reading: Double) -> String {
            metric.format(reading, units, includingUnit: true)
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
            return savedVehicle?.targetPSI.map { "Below \(tireTargetLabel($0)) when parked" }
                ?? "Choose a wheel size in Diagnostics → Tire Pressure"
        default: return nil
        }
    }
}
