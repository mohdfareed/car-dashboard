import Foundation

extension VehicleSession {
    func recordAlert(_ alert: VehicleAlert, _ value: Double?, complete: Bool = true) {
        guard let value else { return }
        let settings = alerts
        if viewingSaved {
            // Editing a limit can change a saved sign, never send or clear a notification.
            _ = alertMonitor.record(
                alert, value: value, settings: settings, complete: complete,
                authorized: false)
            return
        }
        guard state == .live || state == .simulation else { return }
        let previous = alertMonitor.notified
        let send = alertMonitor.record(
            alert, value: value, settings: settings, complete: complete,
            authorized: state == .live && notifications?.authorized == true)
        if previous != alertMonitor.notified, let savedVehicle {
            savedVehicle.notifiedAlerts = alertMonitor.notified.map(\.rawValue).sorted()
            history.save()
        }
        if recorder.active != nil {
            let state = alertMonitor.active.contains(alert) ? "active" : "clear"
            recorder.log(
                .alert, alert.rawValue,
                "\(value) · \(state) · \(send ? "posting" : "no notification")")
        }
        if send {
            let message: String
            if alert == .pressure, let tires, let limit = settings.pressureKPa {
                message = tires.lowPressureMessage(below: limit, units: units)
            } else {
                message = alert.message(value, units: units)
            }
            let recording = recorder.active
            let vehicle = savedVehicle
            notifications?.post(alert, message: message) { [weak self, weak recorder] accepted in
                if !accepted, let self, !self.isSimulation, self.savedVehicle === vehicle {
                    self.alertMonitor.notified.remove(alert)
                    vehicle?.notifiedAlerts?.removeAll { $0 == alert.rawValue }
                    self.history.save()
                }
                guard let recording, recorder?.active == recording else { return }
                recorder?.log(
                    .alert, alert.rawValue, accepted ? "Accepted by iOS" : "Scheduling failed")
            }
        }
    }

    func recordEngineAlert() {
        guard let light = diagnostics.readiness?.checkEngine else { return }
        recorder.check(.engineLight, true, light ? "On" : "Off")
        recordAlert(.engine, light ? 1 : 0)
    }

    var alarmLimits: AlarmLimits {
        preferences.alarmLimits?[vehicle.rawValue] ?? AlarmLimits()
    }

    var alerts: AlertSettings {
        let psi = simulatedGenerated && state == .simulation ? 30 : savedVehicle?.targetPSI
        return vehicle.profile.alerts(preferences.alerts, coldTirePSI: psi, limits: alarmLimits)
    }

    func tireTargetLabel(_ psi: Int) -> String {
        guard units.pressure != .psi, let kPa = vehicle.profile.coldTireKPa(psi) else {
            return "\(psi) psi"
        }
        return Metric.tirePressure.format(kPa, units, includingUnit: true)
    }

    func setLimits(_ limits: AlarmLimits, for alarm: VehicleAlert) {
        guard limits != alarmLimits else { return }
        var profiles = preferences.alarmLimits ?? [:]
        profiles[vehicle.rawValue] = limits
        preferences.alarmLimits = profiles
        resetAlerts([alarm], for: savedVehicle)
        if let metric = alarm.metric { evaluateMeasurement(metric) }
        captureSnapshot()
    }

    func sensorState(_ alarm: VehicleAlert) -> Bool? {
        guard alarm.isSensor else { return nil }
        if alarm == .engine, let light = diagnostics.readiness?.checkEngine { return light }
        return warningLights?[alarm]
    }

    var activeAlarms: [VehicleAlert] {
        VehicleAlert.allCases.filter { alarm in
            if alarm.isSensor, let reported = sensorState(alarm) { return reported }
            return alertMonitor.active.contains(alarm)
        }
    }

    var activeWarnings: [VehicleWarning] {
        let active = activeAlarms
        // Keep the two fuel rules independent, but show only one pump on compact surfaces.
        return active.filter { $0 != .fuel || !active.contains(.fuelLight) }.map(\.sign)
    }

    func evaluateTires() {
        guard let tires = viewingSaved ? displayedTires : tires else { return }
        let pressures = tires.pressures
        recordAlert(.pressure, pressures.min(), complete: pressures.count >= 4)
    }

    func evaluateMeasurement(_ metric: Metric, at now: Date = .now) {
        let value = readings[metric]?.value
        switch metric {
        case .fuel: recordAlert(.fuel, value)
        case .coolant: recordAlert(.coolant, value)
        case .oil: recordAlert(.oil, value)
        case .transmissionTemperature: recordAlert(.transmission, value)
        case .rpm:
            if (value ?? 0) <= 500 { alertMonitor.interruptVoltage() }
        case .voltage:
            let rpm = readings[.rpm]
            let fresh = now.timeIntervalSince(rpm?.updatedAt ?? .distantPast) <= 4
            let sample = alertMonitor.sustainedVoltage(
                value, rpm: fresh ? rpm?.value : nil, settings: alerts, at: now)
            recordAlert(.voltage, sample)
        default: break
        }
    }
}
