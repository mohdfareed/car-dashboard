import Foundation

extension VehicleSession {
    var parkedForDiscovery: Bool {
        state == .live && !inBackground && vehiclePolling != nil
            && readings[.speed]?.value == 0 && gear == .park
    }

    var canStartVehicleCheck: Bool {
        guard !isSimulation, !inBackground, recorder.active == nil else { return false }
        guard state == .live else { return true }
        return (!offers(.speed) || readings[.speed]?.value == 0) && (gear == nil || gear == .park)
    }

    var parkedChecks: [DiscoveryStep] {
        guard let requests = vehiclePolling?.requests, requests.selector != nil else { return [] }
        var checks: [DiscoveryStep] = []
        if requests.clusterSwitches != nil { checks.append(.clusterSwitches) }
        if requests.bodySwitches != nil { checks.append(.bodySwitches) }
        if requests.serviceMiles != nil { checks.append(.service) }
        if requests.oilCandidate != nil && !supported.contains(.oil) {
            checks.append(.oilTemperature)
        }
        if requests.odometer != nil { checks.append(.odometer) }
        return checks
    }

    func parkedStatus(_ step: DiscoveryStep) -> FeatureStatus {
        if let status = checkResults[step] { return status }
        return parkedForDiscovery ? .notChecked : .needsPark
    }

    func startVehicleCheck(after visit: DiscoveryVisit? = nil) {
        guard canStartVehicleCheck else { return }
        startRecording(visit: recorder.nextVisit(after: visit), duration: .seconds(60))
        guard let guide = recorder.discovery else { return }
        checkResults.removeAll()
        unverifiedIndicators.removeAll()
        recorder.completedFeatures = { [weak self] in
            guard let self, self.state == .live else { return nil }
            return self.featureSections
        }
        if state == .live {
            refreshDiagnostics()
            scheduleParkedChecks()
        } else {
            guide.startOnConnection = true
        }
    }

    func scheduleParkedChecks() {
        guard let guide = recorder.discovery, !inBackground else { return }
        guide.startOnConnection = false
        guide.pending = parkedChecks
        if vehiclePolling?.requests.tires != nil && tireScan != .reading && tireScan != .requested {
            guide.pending.append(.tires)
        }
    }

    // One check per fresh speed sample. Never resume queued probes after moving,
    // going into the background, changing vehicles, or stopping the check.
    func advanceCheck(_ guide: VehicleDiscovery, reader: OBDReader, speed: Double?) async throws {
        guard recorder.discovery === guide, !guide.pending.isEmpty, let polling = vehiclePolling
        else { return }
        let step = guide.pending.removeFirst()
        guide.select(step)
        guide.waiting = true
        checkResults[step] = .waiting
        func active() -> Bool {
            polling === vehiclePolling && !inBackground && guide === recorder.discovery
                && guide.step == step && guide.waiting
        }
        func finish(_ status: FeatureStatus, _ detail: String) {
            guard active() else { return }
            checkResults[step] = status
            guide.finish(
                detail, success: status == .unverified || status == .received, recorder: recorder)
        }
        func cancel() {
            finish(.needsPark, "Couldn’t confirm a stop in Park.")
            guide.cancelChecks()
        }
        guard speed == 0, let measured = readings[.speed]?.updatedAt, active() else {
            return cancel()
        }
        let selector = try await polling.readSelector(reader)
        try Task.checkCancellation()
        guard active() else { return }
        record(.selector(selector))
        guard parkedForDiscovery, Date.now.timeIntervalSince(measured) < 3 else { return cancel() }

        let reads = polling.requests
        switch step {
        case .clusterSwitches, .bodySwitches:
            let read = step == .clusterSwitches ? reads.clusterSwitches : reads.bodySwitches
            let probe = try await read?(reader, active)
            try Task.checkCancellation()
            guard active() else { return }
            guard let probe else { return finish(.noReply, "No switch reading") }
            let fields = probe.fields
            guard !fields.isEmpty else {
                return finish(
                    .unavailable, "No matching switches in \(probe.byteCount) data bytes.")
            }
            unverifiedIndicators.formUnion(fields.map(\.alarm))
            let summary = fields.map { "\($0.name) \($0.set ? "set" : "clear")" }
            finish(.unverified, "Unverified · " + summary.joined(separator: " · "))
        case .odometer:
            let values = try await reads.odometer?(reader, active)
            try Task.checkCancellation()
            let found = values?.candidates.isEmpty == false
            finish(found ? .unverified : .noReply, values?.coverage ?? "No reading")
        case .oilTemperature:
            let value = try await reads.oilCandidate?(reader)
            try Task.checkCancellation()
            finish(
                value == nil ? .noReply : .unverified,
                value == nil ? "No reading" : "Candidate only")
        case .service:
            let miles = try await reads.serviceMiles?(reader, active)
            try Task.checkCancellation()
            guard active() else { return }
            acceptServiceCounter(miles)
            finish(
                miles == nil ? .noReply : .unverified,
                miles == nil ? "No usable counter" : "Compare with service records.")
        case .tires:
            let count = try await scanTires(reader, polling: polling, manual: true)
            finish(
                count >= 4 ? .received : count > 0 ? .partial : .noReply,
                "\(count) pressure readings")
        default:
            // Other step IDs are retained to display recordings from earlier app versions.
            guide.cancelChecks()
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

// Report named switch states only. A switch alone doesn't establish a dashboard warning.
extension IndicatorProbe {
    fileprivate var fields: [(alarm: VehicleAlert, name: String, set: Bool)] {
        let switches: [(VehicleAlert, String, Bool?)] = [
            (.oilPressure, "Oil pressure switch", oilPressure),
            (.engine, "Engine light", checkEngine),
            (.passengerBelt, "Passenger buckle", passengerBuckle),
            (.driverBelt, "Driver buckle", driverBuckle),
            (.doorOpen, "Door switch", doorOpen),
        ]
        return switches.compactMap { alarm, name, reading in
            reading.map { (alarm, name, $0) }
        }
    }
}
