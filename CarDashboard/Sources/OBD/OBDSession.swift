import Foundation

/// Only this reader knows about engine addresses, advertised PIDs and adapter commands.
struct OBDSession {
    var engineID: UInt16?
    var advertised: Set<UInt8> = []
    var standard: Set<Metric> = []
    private(set) var polling: VehiclePolling?

    mutating func configure(for vehicle: Vehicle, adapter: AdapterConnection) {
        polling = engineID.flatMap {
            VehiclePolling(
                requests: vehicle.obdRequests(for: adapter.features), engineID: $0,
                limited: adapter.limitedDiagnostics)
        }
    }

    var capabilities: VehicleCapabilities {
        Self.capabilities(
            standard: standard, engineLamp: advertised.contains(1), requests: polling?.requests)
    }

    static func available(for vehicle: Vehicle, adapter: AdapterConnection) -> VehicleCapabilities {
        capabilities(
            standard: Set(OBD.parameters.map(\.metric)), engineLamp: true,
            requests: vehicle.obdRequests(for: adapter.features))
    }

    private static func capabilities(
        standard: Set<Metric>, engineLamp: Bool, requests: VehicleRequests?
    ) -> VehicleCapabilities {
        var signals = requests?.lampSignals ?? []
        if engineLamp { signals.insert(.engine) }
        return VehicleCapabilities(
            metrics: standard.union(requests?.metrics ?? []),
            sensorAlarms: signals, serviceCounter: requests?.serviceMiles != nil)
    }
}

extension VehicleSession {
    var vehiclePolling: VehiclePolling? { obd.polling }

    private var usesAlternateFuelLevel: Bool {
        !obd.advertised.contains(0x2F) && vehiclePolling?.requests.fuelLevel != nil
    }

    func startRecording(visit: DiscoveryVisit? = nil, duration: Duration = .seconds(1800)) {
        guard source == .obd, recorder.active == nil else { return }
        recorder.start(visit: visit, duration: duration)
        guard recorder.active != nil else { return }
        recorder.log(.session, connectionTitle, vehicle.rawValue)
        adapter.recordStatus()
        recordSettings()
        if let issue {
            recorder.log(.session, "Issue before recording", issue.localizedDescription)
            if [.poweredOff, .unavailable, .unauthorized, .pairing, .missingService].contains(issue)
            {
                recorder.check(.bluetooth, false, issue.localizedDescription)
            }
        }
        if state == .live || state == .detecting {
            recorder.check(.bluetooth, true, "Already connected")
        }
        if state == .live {
            recorder.check(.setup, true, "Already running")
            recorder.capabilities(obd.advertised, extraCount: additional.count)
            if let engineID = obd.engineID {
                recorder.log(.session, "Engine", String(format: "%03X", engineID))
            }
            recorder.identification(identity, profile: vehicle)
        }
    }

    // Only a fresh speed reply can start this path. Confirm Park before switching protocols.
    private func checkParkedScan(_ reader: OBDReader, speed: Double) async throws {
        guard let polling = vehiclePolling else { return }
        let manual = tireScan == .requested && !inBackground
        if tireScan == .requested { tireScan = .idle }
        guard polling.shouldCheckPark(speed: speed, manual: manual, gear: gear, rpm: readings[.rpm])
        else { return }
        let selector = try await polling.readSelector(reader)
        try Task.checkCancellation()
        guard polling === vehiclePolling else { return }
        record(.selector(selector))
        guard canReadTires, gear == .park || (manual && !inBackground && gear == nil),
            let measured = readings[.speed]?.updatedAt, Date.now.timeIntervalSince(measured) < 3
        else { return }
        _ = try await scanTires(reader, polling: polling, manual: manual)
    }

    func scanTires(_ reader: OBDReader, polling: VehiclePolling, manual: Bool) async throws -> Int {
        recorder.log(
            .session, manual ? "Manual tire scan" : "Automatic tire scan",
            inBackground ? "Background" : "Foreground")
        tireScan = .reading
        let result = try await polling.readTires(reader)
        try Task.checkCancellation()
        guard polling === vehiclePolling else { return 0 }
        switch result {
        case .failure(let issue):
            if !manual, issue == .noPressures { polling.retryIncompleteScan() }
            tireScan = .unavailable(issue)
            recorder.check(.tires, false, issue.rawValue)
            return 0
        case .success(let reading):
            tireScan = .complete
            let count = recordTires(reading)
            if !manual, count < 4 { polling.retryIncompleteScan() }
            return count
        }
    }

    func record(_ update: VehiclePolling.Update) {
        switch update {
        case .fuelLevel(let level):
            guard usesAlternateFuelLevel else { return }
            recorder.reading(
                .fuel, value: level, background: inBackground, usingAirFlow: usesAirFlow)
            receive(.fuel, value: level)
            if level != nil { saveWidget() }
        case .selector(let selector):
            recorder.check(.selector, selector != nil, selector?.name ?? "No valid reading")
            recordGear(selector)
        case .fluid(let temperature):
            recorder.check(
                .fluid, temperature != nil, temperature == nil ? "No valid reading" : "Received")
            if let temperature { recorder.log(.decoded, "Transmission °C", String(temperature)) }
            receive(.transmissionTemperature, value: temperature)
        case .lights(let warnings):
            recorder.check(
                .lamps, warnings != nil, warnings == nil ? "No valid reading" : "Received")
            recordLights(warnings)
        }
    }

    func poll(using transport: OBDReader) async throws {
        var reader = transport
        try await reader.prepare()
        recorder.prepared(reader)
        let info = try await reader.identify()
        try Task.checkCancellation()
        if let notifications {
            _ = await notifications.refresh()
            try Task.checkCancellation()
        }
        identify(info)
        recorder.identification(info, profile: vehicle)
        recordSettings()
        obd = OBDSession(
            engineID: reader.ecu, advertised: reader.supported,
            standard: Set(reader.parameters.map(\.metric)))
        obd.configure(for: vehicle, adapter: adapter)
        var extraParameters = reader.additionalParameters
        configure(
            reader.parameters.map(\.metric), capabilities: obd.capabilities,
            extra: extraParameters.map(\.reading))
        if recorder.discovery?.startOnConnection == true {
            scheduleParkedChecks()
        }
        // Clear stale values even if the adapter is busy or a request stalls.
        expiry = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                let now = Date.now
                if gear != nil, vehiclePolling?.selectorExpired(at: now) == true { recordGear(nil) }
                if warningLights != nil, vehiclePolling?.lightsExpired(at: now) == true {
                    recordLights(nil)
                }
                var lostInput = false
                for (metric, reading) in readings where !metric.isCalculated && reading.value != nil
                {
                    let fast =
                        metric == .speed || metric == .rpm || metric == .fuelRate
                        || (metric == .airFlow && usesAirFlow)
                    reading.expire(before: now.addingTimeInterval(fast ? -4 : -30))
                    if reading.value == nil { lostInput = true }
                }
                if lostInput { updateTrip(at: now) }
            }
        }
        var schedule = PollSchedule(reader.parameters)
        var misses = 0
        var extraIndex = 0
        var samples = 0

        while !Task.isCancelled {
            if scanRequested && !inBackground {
                scanRequested = false
                // Keep the first scan short. Request the freeze frame on an explicit rescan.
                let update = try await reader.scan(includeFrame: diagnostics.scannedAt != nil)
                try Task.checkCancellation()
                receive(update)
                recorder.scanned(update)
                schedule.recorded(1)
            }
            if state == .live, reader.supported.contains(1),
                schedule.needsReadiness(inBackground: inBackground, alerts: alerts)
            {
                let bytes = try await reader.current(1)
                try Task.checkCancellation()
                var update = diagnostics
                update.readiness = bytes.flatMap(OBD.readiness)
                receive(update)
                schedule.recorded(1)
            }
            let next: OBD.Parameter?
            if inBackground {
                next = schedule.nextInBackground(
                    usesAirFlow: usesAirFlow, alerts: alerts)
            } else {
                next = schedule.next(
                    widgets: preferences.widgets.flatMap(\.metrics), detail: focusedMetric)
            }
            guard let parameter = next else { throw ConnectionIssue.ignition }
            let backgroundRead = inBackground
            let bytes = try await reader.current(parameter.pid)
            try Task.checkCancellation()
            schedule.recorded(parameter.pid)
            let value = bytes.flatMap(parameter.decode)
            if recorder.capturing {
                recorder.reading(
                    parameter.metric, value: value, background: backgroundRead && inBackground,
                    usingAirFlow: usesAirFlow)
            }
            receive(parameter.metric, value: value)
            if value != nil {
                misses = 0
                adapter.receivedSample(
                    engineOrVehicleMoving: engineOrVehicleMoving, stable: samples >= 12)
                if samples >= 12 { saveWidget() }
            } else {
                if parameter.metric == .voltage || parameter.metric == .rpm {
                    alertMonitor.interruptVoltage()
                }
                misses += 1
                if misses >= 6 { throw ConnectionIssue.noReply }
            }
            samples += 1
            if shouldEndBackgroundTrip() { throw ConnectionIssue.ignition }
            if parameter.metric == .speed, let guide = recorder.discovery, !guide.pending.isEmpty {
                try await advanceCheck(guide, reader: reader, speed: value)
            } else if parameter.metric == .speed, let value {
                if value == 0 && !serviceChecked && !inBackground && recorder.discovery == nil
                    && canUseServiceCounter && savedVehicle?.usesOilCounter == true && gear == .park
                {
                    try await readServiceCounter(reader)
                } else {
                    try await checkParkedScan(reader, speed: value)
                }
            }
            if inBackground {
                if value != nil, samples.isMultiple(of: 3), let polling = vehiclePolling,
                    let update = try await polling.next(
                        reader, background: alerts,
                        includeFuel: usesAlternateFuelLevel)
                {
                    try Task.checkCancellation()
                    if polling === vehiclePolling { record(update) }
                }
                try await Task.sleep(for: .milliseconds(500))
                continue
            }
            if value != nil, samples.isMultiple(of: 3), let polling = vehiclePolling,
                let update = try await polling.next(
                    reader, includeFuel: usesAlternateFuelLevel)
            {
                try Task.checkCancellation()
                if polling === vehiclePolling { record(update) }
            }
            // Interleave known extra readings with the usual instruments while parked.
            let discovering =
                recorder.discovery != nil && readings[.speed]?.value == 0
                && recorder.remainingExtras > 0
            if !inBackground, showingDiagnostics || discovering, !additional.isEmpty,
                samples.isMultiple(of: 3)
            {
                let index = extraIndex % additional.count
                let pid = extraParameters[index].id
                let data = try await reader.current(pid)
                try Task.checkCancellation()
                if showingDiagnostics || discovering {
                    extraParameters[index].record(data)
                    receive(extraParameters[index].reading, at: index)
                }
                if discovering {
                    let decoded = data.flatMap { AdditionalParameter(pid, bytes: $0)?.value }
                    recorder.extraReading(pid, decoded: decoded != nil)
                }
                extraIndex += 1
            }
        }
    }
}
