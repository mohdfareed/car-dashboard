import Foundation

extension VehicleSession {
    var parkedForDiscovery: Bool {
        state == .live && !inBackground && vehiclePolling != nil
            && readings[.speed]?.value == 0 && gear == .park
    }

    func supportsCapture(_ step: DiscoveryStep) -> Bool {
        guard let requests = vehiclePolling?.requests else { return false }
        switch step {
        case .odometer, .returnToPark: return requests.odometer != nil
        case .tires: return requests.tires != nil
        case .service: return requests.serviceMiles != nil
        case .electrical: return supported.contains(.voltage) && supported.contains(.rpm)
        default: return step.signal != nil && requests.comparison != nil
        }
    }

    func queueCapture(_ guide: VehicleDiscovery) {
        guard recorder.discovery === guide, !guide.waiting, parkedForDiscovery,
            supportsCapture(guide.step), tireScan != .reading, tireScan != .requested,
            odometerTest != .reading, odometerTest != .requested
        else { return }
        if guide.step == .odometer || guide.step == .returnToPark {
            odometerTest = .idle
            guide.comparedOdometer = nil
        }
        guide.message = nil
        guide.waiting = true
        recorder.checkpoint(guide.step, "Capture requested")
    }

    // Called only from the serialized polling loop after a new speed response.
    func captureDiscovery(_ guide: VehicleDiscovery, reader: OBDReader, speed: Double?) async throws
    {
        guard let polling = vehiclePolling, speed == 0, !inBackground, guide === recorder.discovery,
            guide.waiting, supportsCapture(guide.step), let measured = readings[.speed]?.updatedAt
        else {
            guide.finish("Couldn’t confirm a stop in Park.", success: false, recorder: recorder)
            return
        }
        let step = guide.step
        func active() -> Bool {
            polling === vehiclePolling && !inBackground && guide === recorder.discovery
                && guide.step == step && guide.waiting
        }
        if step == .odometer || step == .returnToPark {
            try await testOdometer(reader, speed: speed, guide: guide)
            guard active() else { return }
            guard case .finished(let values) = odometerTest else {
                guide.finish(
                    "No odometer comparison available.", success: false, recorder: recorder)
                return
            }
            guard !values.candidates.isEmpty else {
                guide.finish(values.coverage, success: false, recorder: recorder)
                return
            }
            if step == .odometer { guide.firstOdometer = values }
            guide.comparedOdometer = values
            guide.waiting = false
            recorder.checkpoint(step, values.coverage)
            return
        }
        let selector = try await polling.readSelector(reader)
        try Task.checkCancellation()
        guard active() else { return }
        record(.selector(selector))
        guard selector == .park, Date.now.timeIntervalSince(measured) < 3 else {
            guide.finish("Couldn’t confirm a stop in Park.", success: false, recorder: recorder)
            return
        }
        if step == .tires {
            let count = try await scanTires(reader, polling: polling, manual: true)
            if active() {
                guide.finish("\(count) pressure readings", success: count >= 4, recorder: recorder)
            }
        } else if let signal = step.signal {
            let bytes = try await polling.requests.comparison?(reader, signal, active)
            try Task.checkCancellation()
            if active() { guide.capture(bytes, recorder: recorder) }
        } else if step == .electrical {
            guard reader.supported.contains(0x42), let rpm = readings[.rpm], (rpm.value ?? 0) > 500,
                Date.now.timeIntervalSince(rpm.updatedAt ?? .distantPast) < 4
            else {
                guide.finish(
                    "Needs a running engine and module voltage.", success: false, recorder: recorder
                )
                return
            }
            let data = try await reader.current(0x42)
            try Task.checkCancellation()
            let volts = data.flatMap { bytes in
                OBD.parameters.first { $0.metric == .voltage }?.decode(bytes)
            }
            if active() { guide.captureVoltage(volts, recorder: recorder) }
        } else if step == .service {
            let miles = try await polling.requests.serviceMiles?(reader, active)
            try Task.checkCancellation()
            guard active() else { return }
            acceptServiceCounter(miles)
            guide.finish(
                miles == nil
                    ? "No usable counter" : "Experimental reading. Compare with your records.",
                success: miles != nil, recorder: recorder)
        } else {
            guide.interrupt()
        }
    }

    // After explicit confirmation, read once per foreground connection in Park.
    func readServiceCounter(_ reader: OBDReader) async throws {
        guard let polling = vehiclePolling, let read = polling.requests.serviceMiles,
            let measured = readings[.speed]?.updatedAt, parkedForDiscovery, canUseServiceCounter,
            savedVehicle?.usesOilCounter == true
        else { return }
        let gear = try await polling.readSelector(reader)
        try Task.checkCancellation()
        guard polling === vehiclePolling else { return }
        record(.selector(gear))
        guard parkedForDiscovery, Date.now.timeIntervalSince(measured) < 3,
            canUseServiceCounter, savedVehicle?.usesOilCounter == true
        else { return }
        func active() -> Bool {
            polling === vehiclePolling && !inBackground && canUseServiceCounter
                && savedVehicle?.usesOilCounter == true && recorder.discovery == nil
        }
        let miles = try await read(reader, active)
        try Task.checkCancellation()
        guard active() else { return }
        acceptServiceCounter(miles)
    }

    private func acceptServiceCounter(_ miles: Int?) {
        serviceChecked = true
        guard let miles else { return }
        serviceCounterMiles = miles
        if canUseServiceCounter, savedVehicle?.usesOilCounter == true {
            evaluateService()
            captureSnapshot()
        }
    }
}

extension OdometerReadings {
    var candidates: [String] {
        zip(
            ["Standard OBD", "Manufacturer", "Instrument cluster"],
            [standard, manufacturer, broadcast]
        )
        .compactMap { name, result in
            switch result {
            case .kilometers, .miles, .unknownUnit: name
            default: nil
            }
        }
    }

    var coverage: String {
        func status(_ result: Result) -> String {
            switch result {
            case .kilometers: "km"
            case .miles: "mi"
            case .unknownUnit: "unknown unit"
            case .unavailable: "unavailable"
            case .unrecognized: "unrecognized"
            case .notAdvertised: "not advertised"
            }
        }
        return
            "Standard \(status(standard)) · Manufacturer \(status(manufacturer)) · Cluster \(status(broadcast))"
    }
}
