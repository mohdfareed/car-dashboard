import Foundation

extension VehicleSession {
    func status(received: Bool, available: Bool = true) -> FeatureStatus {
        if received {
            if isSimulation { return .simulated }
            return viewingSaved ? .saved : .received
        }
        guard hasDashboard else { return .notChecked }
        if !available { return .unavailable }
        return viewingSaved ? .notChecked : .waiting
    }

    func status(for metric: Metric) -> FeatureStatus {
        if metric == .tirePressure {
            if let sample = viewingSaved ? displayedTires : tires {
                if sample.pressures.count < 4 { return .partial }
                return status(received: true)
            }
            if case .unavailable = tireScan { return .noReply }
            if state == .live && offers(metric) && !canReadTires { return .needsPark }
        }
        let received = metric == .gear ? gear != nil : readings[metric]?.value != nil
        if !received && offers(metric) {
            if metric.usesFuelPrice && preferences.effectivePricePerLiter == nil { return .price }
            if metric == .economy { return .needsDrive }
            if attempted.contains(metric) { return .noReply }
        }
        return status(received: received, available: offers(metric))
    }

    func status(for alarm: VehicleAlert) -> FeatureStatus {
        if alarm.isSensor {
            let received = sensorState(alarm) != nil
            if !received, state == .live, unverifiedIndicators.contains(alarm) {
                return .unverified
            }
            let checked = alarm == .engine ? diagnostics.scannedAt != nil : checkedLamps
            if !received, checked, state == .live, sensorAlarms.contains(alarm) { return .noReply }
            return status(received: received, available: sensorAlarms.contains(alarm))
        }
        guard let metric = alarm.metric else {
            return oilReminder.dueDate != nil || oilReminder.counterMiles != nil
                ? .configured : .notChecked
        }
        let reading = status(for: metric)
        guard [.received, .saved, .simulated].contains(reading) else { return reading }
        let configured =
            switch alarm {
            case .fuel: alerts.fuelPercent != nil
            case .coolant: alerts.coolantCelsius != nil
            case .oil: alerts.oilCelsius != nil
            case .transmission: alerts.transmissionCelsius != nil
            case .pressure: alerts.pressureKPa != nil
            case .voltage: alerts.voltage != nil && supported.contains(.rpm)
            default: false
            }
        return configured ? .configured : .needsLimit
    }

    var featureSections: [FeatureSection] {
        func result(_ received: Bool, attempted: Bool = false) -> FeatureStatus {
            if !received && attempted && state == .live { return .noReply }
            return status(received: received)
        }
        let identified = state == .live
        var sections = [
            FeatureSection(
                "Identification",
                [
                    (
                        "Vehicle identification",
                        result(
                            identity.vin != nil || savedVehicle != nil || isSimulation,
                            attempted: identified)
                    ),
                    ("Computer name", result(identity.computer != nil, attempted: identified)),
                    (
                        "Calibration ID",
                        result(!identity.calibrations.isEmpty, attempted: identified)
                    ),
                    (
                        "Verification number",
                        result(!identity.verificationNumbers.isEmpty, attempted: identified)
                    ),
                ])
        ]
        let scanned = diagnostics.scannedAt != nil
        var checks = [
            ("Emissions readiness", result(diagnostics.readiness != nil, attempted: scanned))
        ]
        for group in CodeGroup.allCases {
            checks.append(
                (
                    "\(group.rawValue) codes",
                    result(diagnostics.codes[group] != nil, attempted: scanned)
                ))
        }
        let frame = diagnostics.freezeFrame != nil
        checks.append(
            (
                "Freeze frame",
                frame || diagnostics.requestedFrame
                    ? result(frame, attempted: true) : .notChecked
            ))
        sections.append(FeatureSection("Diagnostics", checks))
        if !isSimulation && !parkedChecks.isEmpty {
            sections.append(
                FeatureSection("Parked Checks", parkedChecks.map { ($0.title, parkedStatus($0)) }))
        }
        let alarms = VehicleAlert.allCases
        sections.append(
            FeatureSection(
                "Sensor Alarms", VehicleAlert.sensors.map { ($0.sign.name, status(for: $0)) }))
        for category in Category.allCases {
            let metrics = Metric.sensors.filter { $0.definition.category == category }
            sections.append(
                FeatureSection(category.rawValue, metrics.map { ($0.name, status(for: $0)) }))
        }
        if !additional.isEmpty {
            sections.append(
                FeatureSection(
                    "Other Readings",
                    additional.map {
                        ($0.name, result($0.value != nil || lastExtra[$0.id] != nil))
                    }))
        }
        sections.append(
            FeatureSection("Calculated", Metric.calculated.map { ($0.name, status(for: $0)) }))
        sections.append(
            FeatureSection(
                "Generated Alarms",
                alarms.filter { !$0.isSensor }.map {
                    ($0.sign.name, status(for: $0))
                }))
        return sections
    }
}
