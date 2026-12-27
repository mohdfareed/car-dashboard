import Foundation
import WidgetKit

enum Source: String {
    case simulation = "Simulation"
    case obd = "OBD-II"
}

enum ConnectionState: String {
    case offline = "Disconnected"
    case connecting = "Connecting"
    case detecting = "Reading vehicle"
    case live = "Live"
    case simulation = "Simulation"
}

@Observable
final class VehicleSession {
    var vehicle: Vehicle { source == .simulation ? .camry : preferences.vehicle ?? .generic }
    @ObservationIgnored private var trip = Trip()
    @ObservationIgnored private let snapshotURL: URL?
    private var previewURL: URL? { VehicleSnapshot.previewFile(for: snapshotURL) }
    @ObservationIgnored private var lastSave: Date?
    @ObservationIgnored private var latestSnapshot: VehicleSnapshot?

    var usesAirFlow: Bool {
        vehicle == .camry && !supported.contains(.fuelRate) && supported.contains(.airFlow)
    }

    func selectVehicle(_ vehicle: Vehicle) {
        guard vehicle != self.vehicle else { return }
        clearSnapshot()
        preferences.vehicle = vehicle
        resetTrip()
    }

    func resetTrip() {
        trip = Trip()
        latestSnapshot = nil
        lastSave = nil
        for metric in Metric.calculated {
            supported.remove(metric)
            readings[metric] = nil
        }
        if supported.contains(.speed) { supported.insert(.tripDistance) }
        if supported.contains(.fuel), vehicle.tankLiters != nil {
            supported.insert(.fuelRemaining)
        }
        if supported.contains(.fuelRate) || usesAirFlow {
            supported.formUnion([.tripFuel, .tripCost])
            if supported.contains(.speed) {
                supported.insert(.economy)
                if supported.contains(.fuelRemaining) { supported.insert(.estimatedRange) }
            }
        }
        for metric in supported where metric.isCalculated { readings[metric] = Reading() }
    }

    private func updateTrip(at now: Date = .now) {
        let speed = readings[.speed]?.value
        let level = readings[.fuel]?.value
        let rate =
            usesAirFlow
            ? Trip.gasolineRate(airFlow: readings[.airFlow]?.value) : readings[.fuelRate]?.value
        let capacity = vehicle.tankLiters
        let range = trip.sample(speed: speed, rate: rate, level: level, capacity: capacity, at: now)
        readings[.estimatedRange]?.record(range, at: now)
        readings[.fuelRemaining]?.record(Trip.remaining(level: level, capacity: capacity), at: now)
        readings[.tripDistance]?.record(speed == nil ? nil : trip.distance, at: now)
        readings[.tripFuel]?.record(rate == nil ? nil : trip.fuel, at: now)
        let cost = preferences.pricePerLiter.map { $0 * trip.fuel }
        readings[.tripCost]?.record(rate == nil ? nil : cost, at: now)
        readings[.economy]?.record(speed == nil || rate == nil ? nil : trip.economy, at: now)
    }

    // Retain the last good sample through the missed replies that signal a disconnect.
    private func captureSnapshot() {
        guard snapshotURL != nil, source == .obd, state == .live else { return }
        let date = Date.now
        if let latestSnapshot, date.timeIntervalSince(latestSnapshot.date) < 1,
            latestSnapshot.checkEngine == diagnostics.readiness?.checkEngine
        {
            return
        }
        if let snapshot = makeSnapshot(name: vehicle.name, at: date) {
            latestSnapshot = snapshot
        }
    }

    private func makeSnapshot(name: String, at date: Date) -> VehicleSnapshot? {
        let units = preferences.units
        func formatted(_ metric: Metric) -> String? {
            readings[metric]?.value.map { metric.format($0, units) }
        }
        let distance = formatted(.tripDistance)
        let voltage = formatted(.voltage)
        let fuel = readings[.fuel]?.value
        let light = diagnostics.readiness?.checkEngine
        guard distance != nil || fuel != nil || voltage != nil || light != nil else { return nil }
        return VehicleSnapshot(
            date: date, name: name, fuelPercent: fuel, range: formatted(.estimatedRange),
            distance: distance, distanceUnit: Metric.tripDistance.unit(units),
            economy: formatted(.economy).map {
                "\(usesAirFlow ? "≈" : "")\($0) \(Metric.economy.unit(units))"
            },
            voltage: voltage.map { "\($0) V" }, checkEngine: light)
    }

    private func saveSnapshot(final: Bool = false) {
        guard let snapshotURL, let snapshot = latestSnapshot else { return }
        if let lastSave,
            snapshot.date == lastSave || (!final && snapshot.date.timeIntervalSince(lastSave) < 300)
        {
            return
        }
        guard (try? snapshot.save(to: snapshotURL)) != nil else { return }
        lastSave = snapshot.date
        reloadWidget()
    }

    private func clearSnapshot() {
        latestSnapshot = nil
        lastSave = nil
        guard let snapshotURL else { return }
        try? FileManager.default.removeItem(at: snapshotURL)
        if let previewURL { try? FileManager.default.removeItem(at: previewURL) }
        reloadWidget()
    }

    private func reloadWidget() {
        if let snapshotURL, snapshotURL == VehicleSnapshot.file {
            WidgetCenter.shared.reloadTimelines(ofKind: VehicleSnapshot.kind)
        }
    }

    let adapter = CXConnection()
    private let defaults: UserDefaults
    var preferences: Preferences {
        didSet { preferences.save(to: defaults) }
    }
    private(set) var source: Source
    private(set) var state = ConnectionState.offline
    private(set) var issue: ConnectionIssue?
    private(set) var adapterID: UUID?
    var connectionTitle: String {
        if adapter.scanning {
            if !adapter.devices.isEmpty { return "Choose an adapter" }
            return adapterID == nil ? "Searching for OBDLink CX" : "Waiting for OBDLink CX"
        }
        return state.rawValue
    }
    private(set) var diagnostics = Diagnostics()
    private(set) var supported: Set<Metric> = []
    private(set) var readings: [Metric: Reading] = [:]
    private(set) var additional: [AdditionalParameter] = []
    private(set) var scanningCodes = false
    private(set) var simulatedFault = false
    var focusedMetric: Metric?
    var showingAll = false {
        didSet {
            if !showingAll && source == .obd {
                additional = additional.map { AdditionalParameter($0.id) }
            }
        }
    }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var scanRequested = false

    init(defaults: UserDefaults = .standard, source: Source = .obd, snapshotURL: URL? = nil) {
        self.snapshotURL = snapshotURL
        self.defaults = defaults
        preferences = Preferences.load(from: defaults)
        self.source = source
        adapterID = defaults.string(forKey: "adapter").flatMap(UUID.init(uuidString:))
        adapter.onConnecting = { [weak self] in self?.state = .connecting }
        adapter.onReady = { [weak self] id in
            guard let self, source == .obd, state == .connecting else { return }
            adapterID = id
            defaults.set(id.uuidString, forKey: "adapter")
            startOBD()
        }
        adapter.onFailure = { [weak self] issue in self?.connectionFailed(issue) }
    }

    func activate() {
        guard state == .offline, !adapter.scanning else { return }
        if source == .simulation {
            simulate()
        } else {
            scanForAdapters()
        }
    }

    func suspend() {
        // Going Home ends the session. Only Simulator has a separate preview file.
        if state == .simulation, let previewURL,
            let preview = makeSnapshot(name: "Simulation", at: .now),
            (try? preview.save(to: previewURL)) != nil
        {
            reloadWidget()
        }
        stop()
        source = .obd
        simulatedFault = false
    }

    func forgetAdapter() {
        clearSnapshot()
        adapterID = nil
        defaults.removeObject(forKey: "adapter")
        scanForAdapters()
    }

    private func connectionFailed(_ reason: ConnectionIssue) {
        guard source == .obd else { return }
        stop(reason)
        guard reason != .unauthorized && reason != .unavailable else { return }
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.scanForAdapters()
        }
    }

    func select(_ source: Source) {
        guard source != self.source else { return }
        if source == .obd, let previewURL {
            try? FileManager.default.removeItem(at: previewURL)
            reloadWidget()
        }
        stop()
        simulatedFault = false
        self.source = source
        activate()
    }

    func stop(_ reason: ConnectionIssue? = nil) {
        saveSnapshot(final: true)
        latestSnapshot = nil
        lastSave = nil
        task?.cancel()
        task = nil
        expiry?.cancel()
        expiry = nil
        adapter.close()
        state = .offline
        issue = reason
        readings.removeAll()
        additional.removeAll()
        diagnostics = Diagnostics()
        supported.removeAll()
        scanningCodes = false
        scanRequested = false
    }

    func scanForAdapters() {
        guard source == .obd else { return }
        stop()
        adapter.scan(preferred: adapterID)
    }

    func connect(_ device: CXConnection.Device) {
        guard source == .obd, state == .offline else { return }
        issue = nil
        adapter.connect(device)
    }

    func refreshDiagnostics() {
        if state == .simulation {
            diagnostics = Drive.diagnostics(fault: simulatedFault)
        } else if state == .live {
            scanRequested = true
            scanningCodes = true
        }
    }

    func setSimulatedFault(_ enabled: Bool) {
        guard source == .simulation else { return }
        simulatedFault = enabled
        refreshDiagnostics()
    }

    func setDrive(_ drive: Drive) {
        preferences.drive = drive
        if source == .simulation { simulate() }
    }

    private func configure(_ metrics: [Metric]) {
        supported = Set(metrics)
        readings = Dictionary(uniqueKeysWithValues: metrics.map { ($0, Reading()) })
        resetTrip()
    }

    private func simulate() {
        stop()
        state = .simulation
        configure(Metric.sensors)
        additional = Drive.additional
        refreshDiagnostics()
        let drive = preferences.drive
        #if DEBUG
            // Keep captures reproducible, including history, without pausing mid-transition.
            if ProcessInfo.processInfo.arguments.contains("-UITesting") {
                let start = Date.now.addingTimeInterval(-12)
                for t in 0...12 {
                    sample(drive, seconds: Double(t), at: start.addingTimeInterval(Double(t)))
                }
                return
            }
        #endif
        let start = ContinuousClock.now
        sample(drive, seconds: 0, at: .now)
        task = Task { [weak self] in
            while self != nil {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                let duration = start.duration(to: .now).components
                let t = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
                self?.sample(drive, seconds: t, at: .now)
            }
        }
    }

    private func sample(_ drive: Drive, seconds: Double, at date: Date) {
        for (metric, value) in drive.readings(seconds: seconds) {
            readings[metric]?.record(value, at: date)
        }
        updateTrip(at: date)
    }

    private func startOBD() {
        guard state == .connecting else { return }
        state = .detecting
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try await poll(using: OBDReader(exchange: adapter.exchange))
            } catch {
                if !Task.isCancelled { connectionFailed(error as? ConnectionIssue ?? .interrupted) }
            }
        }
    }

    func poll(using transport: OBDReader) async throws {
        var reader = transport
        try await reader.prepare()
        try Task.checkCancellation()
        configure(reader.parameters.map(\.metric))
        additional = reader.additionalPIDs.map { AdditionalParameter($0) }
        // Clear stale values even if the adapter is busy or a request stalls.
        expiry = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                let now = Date.now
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
        var lastReadiness = Date.now
        var extraIndex = 0
        var samples = 0

        while !Task.isCancelled {
            if scanRequested {
                scanRequested = false
                // Keep the first scan short. Request the freeze frame on an explicit rescan.
                let update = try await reader.scan(includeFrame: diagnostics.scannedAt != nil)
                try Task.checkCancellation()
                diagnostics = update
                captureSnapshot()
                scanningCodes = false
                lastReadiness = .now
            }
            if reader.supported.contains(1), Date.now.timeIntervalSince(lastReadiness) >= 15 {
                let bytes = try await reader.current(1)
                try Task.checkCancellation()
                diagnostics.readiness = bytes.flatMap(OBD.readiness)
                lastReadiness = .now
            }
            guard
                let parameter = schedule.next(
                    widgets: preferences.widgets.map(\.metric), detail: focusedMetric)
            else {
                throw ConnectionIssue.ignition
            }
            let bytes = try await reader.current(parameter.pid)
            try Task.checkCancellation()
            let value = bytes.flatMap(parameter.decode)
            readings[parameter.metric]?.record(value)
            if parameter.metric == .speed || parameter.metric == .fuel
                || parameter.metric == .fuelRate
                || (parameter.metric == .airFlow && usesAirFlow)
            {
                updateTrip()
            }
            if value != nil {
                misses = 0
                if state != .live {
                    state = .live
                    refreshDiagnostics()
                }
                captureSnapshot()
                if samples >= 12 { saveSnapshot() }
            } else {
                misses += 1
                if misses >= 6 { throw ConnectionIssue.noReply }
            }
            samples += 1
            // Extra parameters are only needed in All. Keep polling the instruments between them.
            if showingAll, !additional.isEmpty, samples.isMultiple(of: 3) {
                let index = extraIndex % additional.count
                let pid = additional[index].id
                let data = try await reader.current(pid)
                try Task.checkCancellation()
                if showingAll { additional[index] = AdditionalParameter(pid, bytes: data) }
                extraIndex += 1
            }
            try await Task.sleep(for: .milliseconds(35))
        }
    }
}
