import Foundation
import SwiftData
import WidgetKit

extension VehicleSnapshot {
    fileprivate mutating func apply(_ units: DisplayUnits, price: Double?) {
        self.units = units
        // Leave earlier snapshots' numbers and labels together until a fresh reading arrives.
        guard let trip else { return }
        distanceUnit = Metric.tripDistance.unit(units)
        distance = trip.distanceKilometers.map { Metric.tripDistance.format($0, units) }
        range = trip.rangeKilometers.map { Metric.estimatedRange.format($0, units) }
        fillCost = Trip.cost(liters: trip.litersToFill, pricePerLiter: price)
            .map { Metric.fillCost.format($0, units) }
        tripCost = Trip.cost(liters: trip.litersUsed, pricePerLiter: price)
            .map { Metric.tripCost.format($0, units) }
    }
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
    let recorder: SessionRecorder
    let history: VehicleHistory
    private(set) var identity = VehicleIdentity()
    private(set) var savedVehicle: SavedVehicle?
    private var connectedProfile: Vehicle?
    private let notifications: AlertNotifications?
    private var alertMonitor = AlertMonitor()
    var vehicle: Vehicle {
        source == .simulation ? .camry : connectedProfile ?? preferences.vehicle ?? .generic
    }
    @ObservationIgnored private var lastCheckpoint = Date.distantPast
    @ObservationIgnored private var trip = Trip()
    private(set) var estimate = RangeEstimate()
    var rangeBasis: RangeEstimate.Basis { estimate.basis }
    @ObservationIgnored private let snapshotURL: URL?
    private var previewURL: URL? { VehicleSnapshot.previewFile(for: snapshotURL) }
    @ObservationIgnored private var lastSave: Date?
    @ObservationIgnored private var latestSnapshot: VehicleSnapshot?

    var usesAirFlow: Bool {
        vehicle == .camry && !supported.contains(.fuelRate) && supported.contains(.airFlow)
    }

    func selectVehicle(_ vehicle: Vehicle) {
        guard source == .obd, vehicle != self.vehicle else { return }
        recorder.log(.session, "Selected profile", vehicle.rawValue)
        clearSnapshot()
        clearVehicleReadings()
        if identity.vin != nil {
            connectedProfile = vehicle
            savedVehicle?.profile = vehicle.rawValue
            history.save()
        } else {
            preferences.vehicle = vehicle
            estimate = RangeEstimate()
        }
        resetTrip()
    }

    private func identify(_ info: VehicleIdentity) {
        identity = info
        savedVehicle = info.vin.flatMap(history.match)
        alertMonitor = AlertMonitor()
        alertMonitor.notified = Set(
            (savedVehicle?.notifiedAlerts ?? []).compactMap(VehicleAlert.init(rawValue:)))
        // An unfamiliar VIN must never inherit the fallback profile of another car.
        connectedProfile = info.vin.map { savedVehicle?.vehicle ?? $0.vehicle ?? .generic }
        estimate = RangeEstimate(
            distance: savedVehicle?.distance ?? 0, fuel: savedVehicle?.fuel ?? 0)
        lastCheckpoint = .now
        if snapshotURL != nil,
            savedVehicle == nil || defaults.data(forKey: "snapshotVehicle") != savedVehicle?.key
        {
            clearSnapshot()
        }
    }

    private func saveHistory() {
        guard source == .obd, let savedVehicle else { return }
        savedVehicle.distance = estimate.distance
        savedVehicle.fuel = estimate.fuel
        history.save()
    }

    func forgetVehicle(_ saved: SavedVehicle) {
        if defaults.data(forKey: "snapshotVehicle") == saved.key { clearSnapshot() }
        if savedVehicle === saved {
            alertMonitor = AlertMonitor()
            savedVehicle = nil
            estimate = RangeEstimate()
            tires?.order = nil
            resetTrip()
        }
        history.remove(saved)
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
            supported.formUnion([.fuelRemaining, .fillCost])
            if vehicle.ratedKmPerLiter != nil { supported.insert(.estimatedRange) }
        }
        if supported.contains(.fuelRate) || usesAirFlow {
            supported.formUnion([.tripFuel, .tripCost])
            if supported.contains(.speed) { supported.insert(.economy) }
        }
        for metric in supported where metric.isCalculated { readings[metric] = Reading() }
        if let time = readings[.fuel]?.updatedAt {
            updateRange(consumed: 0, at: time)
            updateCosts(at: time)
        }
    }

    private func updateTrip(at now: Date = .now) {
        let speed = readings[.speed]?.value
        let rate =
            usesAirFlow
            ? Trip.gasolineRate(airFlow: readings[.airFlow]?.value) : readings[.fuelRate]?.value
        let capacity = vehicle.tankLiters
        let previousFuel = trip.fuel
        estimate.learn(trip.sample(speed: speed, rate: rate, at: now))
        let used = trip.fuel - previousFuel
        if state == .simulation, let capacity, let tank = readings[.fuel] {
            tank.record(max(0, (tank.value ?? 73) - 100 * used / capacity), at: now)
        }
        updateRange(consumed: used, at: now)
        if savedVehicle != nil, now.timeIntervalSince(lastCheckpoint) >= 300 {
            saveHistory()
            lastCheckpoint = now
        }
        readings[.tripDistance]?.record(speed == nil ? nil : trip.distance, at: now)
        readings[.tripFuel]?.record(rate == nil ? nil : trip.fuel, at: now)
        updateCosts(at: now)
        readings[.economy]?.record(speed == nil || rate == nil ? nil : trip.economy, at: now)
    }

    private var litersToFill: Double? {
        guard let capacity = vehicle.tankLiters, let remaining = readings[.fuelRemaining]?.value
        else { return nil }
        return max(0, capacity - remaining)
    }

    private func updateCosts(at now: Date) {
        let price = preferences.pricePerLiter
        readings[.fillCost]?.record(Trip.cost(liters: litersToFill, pricePerLiter: price), at: now)
        readings[.tripCost]?.record(
            Trip.cost(liters: readings[.tripFuel]?.value, pricePerLiter: price), at: now)
    }

    private func updateRange(consumed: Double, at now: Date) {
        let tank = readings[.fuel]
        let capacity = vehicle.tankLiters
        let remaining = Trip.remaining(level: tank?.value, capacity: capacity)
        readings[.fuelRemaining]?.record(remaining, at: now)
        let filtered = estimate.updateTank(
            remaining: remaining, capacity: capacity, measuredAt: tank?.updatedAt,
            consumed: consumed)
        let range = estimate.kilometers(remaining: filtered, vehicle: vehicle)
        readings[.estimatedRange]?.record(range, at: now)
    }

    private func recordAlert(_ alert: VehicleAlert, _ value: Double?, complete: Bool = true) {
        guard source == .obd, state == .live, let value else { return }
        let previous = alertMonitor.notified
        let send = alertMonitor.record(
            alert, value: value, settings: preferences.alerts, complete: complete,
            authorized: notifications?.authorized == true)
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
            if alert == .pressure, let tires, let limit = preferences.alerts.pressureKPa {
                message = tires.lowPressureMessage(below: limit, units: units)
            } else {
                message = alert.message(value, units: units)
            }
            let recording = recorder.active
            notifications?.post(alert, message: message) { [weak recorder] accepted in
                guard let recording, recorder?.active == recording else { return }
                recorder?.log(
                    .alert, alert.rawValue, accepted ? "Accepted by iOS" : "Scheduling failed")
            }
        }
    }

    private func recordEngineAlert() {
        guard let light = diagnostics.readiness?.checkEngine else { return }
        recorder.check(.engineLight, true, light ? "On" : "Off")
        recordAlert(.engine, light ? 1 : 0)
    }

    var activeWarnings: [VehicleWarning] {
        var signs: [VehicleWarning] = []
        if diagnostics.readiness?.checkEngine == true { signs.append(.engine) }
        if warningLights?.abs == true { signs.append(.abs) }
        if warningLights?.brake == true { signs.append(.brake) }
        if warningLights?.slip == true { signs.append(.slip) }
        if warningLights?.airbag == true { signs.append(.airbag) }
        for alert in VehicleAlert.allCases
        where alert != .engine && alertMonitor.active.contains(alert) {
            signs.append(alert.sign)
        }
        return signs
    }

    // Retain the last good sample through the missed replies that signal a disconnect.
    private func captureSnapshot() {
        guard snapshotURL != nil, source == .obd, state == .live else { return }
        let date = Date.now
        if let latestSnapshot, date.timeIntervalSince(latestSnapshot.date) < 1,
            latestSnapshot.signs == activeWarnings
        {
            return
        }
        if let snapshot = makeSnapshot(name: vehicle.name, at: date) {
            let changed = (latestSnapshot?.signs ?? []) != snapshot.signs
            latestSnapshot = snapshot
            if changed { saveSnapshot(final: true) }
        }
    }

    private func makeSnapshot(name: String, at date: Date) -> VehicleSnapshot? {
        let distance = readings[.tripDistance]?.value
        let fuel = readings[.fuel]?.value
        let warnings = activeWarnings
        guard distance != nil || fuel != nil || !warnings.isEmpty || diagnostics.readiness != nil
        else { return nil }
        var snapshot = VehicleSnapshot(
            date: date, name: name, fuelPercent: fuel,
            distanceUnit: Metric.tripDistance.unit(units), warnings: warnings,
            trip: .init(
                rangeKilometers: readings[.estimatedRange]?.value, distanceKilometers: distance,
                litersToFill: litersToFill, litersUsed: readings[.tripFuel]?.value))
        snapshot.apply(units, price: preferences.pricePerLiter)
        return snapshot
    }

    private func saveSnapshot(final: Bool = false) {
        guard let snapshotURL, let snapshot = latestSnapshot else { return }
        if let lastSave,
            snapshot.date == lastSave || (!final && snapshot.date.timeIntervalSince(lastSave) < 300)
        {
            return
        }
        guard (try? snapshot.save(to: snapshotURL)) != nil else { return }
        defaults.set(savedVehicle?.key, forKey: "snapshotVehicle")
        lastSave = snapshot.date
        reloadWidget()
    }

    private func showSimulationPreview() {
        guard state == .simulation, let previewURL,
            let preview = makeSnapshot(name: "Simulation", at: .now),
            (try? preview.save(to: previewURL)) != nil
        else { return }
        reloadWidget()
    }

    private func clearSimulationPreview() {
        guard let previewURL, (try? FileManager.default.removeItem(at: previewURL)) != nil
        else { return }
        reloadWidget()
    }

    private func clearSnapshot() {
        latestSnapshot = nil
        lastSave = nil
        guard let snapshotURL else { return }
        defaults.removeObject(forKey: "snapshotVehicle")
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
    private(set) var units: DisplayUnits
    var preferences: Preferences {
        didSet {
            preferences.save(to: defaults)
            if preferences.alerts != oldValue.alerts
                || preferences.connectInBackground != oldValue.connectInBackground
            {
                recordSettings()
            }
            if preferences.alerts != oldValue.alerts {
                let changed = preferences.alerts.changes(from: oldValue.alerts)
                alertMonitor.reset(changed)
                if source == .obd {
                    for vehicle in history.vehicles {
                        vehicle.notifiedAlerts?.removeAll { key in
                            changed.contains { $0.rawValue == key }
                        }
                    }
                    history.save()
                    captureSnapshot()
                }
            }
            if preferences.color != oldValue.color || preferences.appearance != oldValue.appearance
            {
                updateWidgetAppearance()
            }
            refreshUnits(priceChanged: preferences.pricePerLiter != oldValue.pricePerLiter)
        }
    }

    private func updateWidgetAppearance() {
        guard let snapshotURL else { return }
        let style = DashboardAppearance(theme: preferences.appearance, color: preferences.color)
        guard style != DashboardAppearance.load(beside: snapshotURL),
            (try? style.save(beside: snapshotURL)) != nil
        else { return }
        reloadWidget()
    }

    func refreshUnits(for locale: Locale = .current, priceChanged: Bool = false) {
        let updated = preferences.displayUnits(for: locale)
        guard units != updated || priceChanged else { return }
        units = updated
        if priceChanged {
            for metric in supported where metric.usesFuelPrice { readings[metric] = Reading() }
            updateCosts(at: .now)
        }
        latestSnapshot?.apply(updated, price: preferences.pricePerLiter)
        updateWidgetSummary()
    }

    private func updateWidgetSummary() {
        for case let url? in [snapshotURL, previewURL] {
            guard let saved = VehicleSnapshot.load(from: url) else { continue }
            var snapshot = saved
            snapshot.apply(units, price: preferences.pricePerLiter)
            guard snapshot != saved else { continue }
            if (try? snapshot.save(to: url)) != nil { reloadWidget() }
        }
    }

    private(set) var source: Source
    private(set) var state = ConnectionState.offline
    private(set) var issue: ConnectionIssue?
    private(set) var adapterID: UUID?
    @ObservationIgnored private var inBackground = false
    @ObservationIgnored private var stoppedSince: Date?
    @ObservationIgnored private var waitingForReturn = false
    private var canConnectInBackground: Bool {
        adapterID != nil && preferences.connectInBackground
    }
    @ObservationIgnored private var retried = false
    private(set) var retryScheduled = false
    var canRetryConnection: Bool {
        source == .obd && state == .offline && !adapter.scanning && !retryScheduled
            && issue != .unavailable && issue != .unauthorized && issue != .poweredOff
    }
    var connectionTitle: String {
        if retryScheduled { return "Retrying connection…" }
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
    private(set) var simulatedWarnings = false
    private(set) var gear: GearSelector?
    private(set) var warningLights: WarningLights?
    private(set) var tires: TireSample?
    enum TireScanState { case idle, requested, reading, complete, unavailable }
    private(set) var tireScan = TireScanState.idle
    @ObservationIgnored private var parkedScan = ParkedScan()

    var displayedTires: TireSample? {
        if let tires { return tires }
        guard source == .obd, vehicle == .camry else { return nil }
        return savedVehicle?.lastTires
    }

    private var engineID: UInt16?
    private var canPollCamry: Bool { vehicle == .camry && engineID == 0x7E8 }
    @ObservationIgnored private var nextSelector = Date.distantPast
    @ObservationIgnored private var nextFluid = Date.distantPast
    @ObservationIgnored private var nextWarnings = Date.distantPast
    var focusedMetric: Metric?
    var showingDiagnostics = false {
        didSet {
            if !showingDiagnostics && source == .obd {
                for index in additional.indices { additional[index].record(nil) }
            }
        }
    }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var scanRequested = false

    init(
        defaults: UserDefaults = .standard, source: Source = .obd, snapshotURL: URL? = nil,
        historyStore: ModelContainer? = nil, notifications: AlertNotifications? = nil,
        recorder: SessionRecorder = SessionRecorder()
    ) {
        self.recorder = recorder
        self.notifications = notifications
        history = VehicleHistory(store: historyStore)
        self.snapshotURL = snapshotURL
        self.defaults = defaults
        let saved = Preferences.load(from: defaults)
        preferences = saved
        units = saved.displayUnits()
        self.source = source
        adapterID = defaults.string(forKey: "adapter").flatMap(UUID.init(uuidString:))
        adapter.recorder = recorder
        adapter.onConnecting = { [weak self] in self?.state = .connecting }
        adapter.onReady = { [weak self] id in
            guard let self, source == .obd, state == .connecting else { return }
            if let adapterID, adapterID != id {
                clearSnapshot()
            }
            adapterID = id
            defaults.set(id.uuidString, forKey: "adapter")
            startOBD()
        }
        adapter.onFailure = { [weak self] issue in self?.connectionFailed(issue) }
        updateWidgetSummary()
        updateWidgetAppearance()
    }

    private func recordSettings() {
        recorder.settings(
            preferences.alerts, background: preferences.connectInBackground,
            authorized: notifications?.authorized == true)
    }

    func startRecording() {
        guard source == .obd, recorder.active == nil else { return }
        recorder.start()
        guard recorder.active != nil else { return }
        recorder.log(.session, connectionTitle, vehicle.rawValue)
        adapter.recordStatus()
        recordSettings()
        if let issue {
            recorder.failed(issue)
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
            if let engineID { recorder.log(.session, "Engine", String(format: "%03X", engineID)) }
            recorder.identification(identity, profile: vehicle)
        }
    }

    func restoreConnection() {
        guard source == .obd, canConnectInBackground else { return }
        inBackground = true
        scanForAdapters()
    }

    func activate() {
        if let notifications { Task { _ = await notifications.refresh() } }
        recorder.log(.session, "Foreground")
        inBackground = false
        stoppedSince = nil
        refreshUnits()
        if source == .obd { clearSimulationPreview() }
        guard state == .offline, !adapter.scanning, !retryScheduled else { return }
        if source == .simulation {
            simulate()
        } else {
            scanForAdapters()
        }
    }

    func suspend() {
        inBackground = canConnectInBackground
        recorder.log(
            .session, "Background",
            inBackground ? "Trip polling enabled" : "No background connection")
        if tireScan == .requested { tireScan = .idle }
        if source == .simulation {
            guard state == .simulation else { return }
            showSimulationPreview()
            stop()
            source = .obd
            simulatedFault = false
            simulatedWarnings = false
            if canConnectInBackground { scanForAdapters() }
        } else if canConnectInBackground && !retryScheduled {
            // Keep both a pending CX connection and an active trip across app switches.
            saveHistory()
            saveSnapshot(final: true)
        } else {
            stop()
        }
    }

    func forgetAdapter() {
        stop()
        clearSnapshot()
        adapterID = nil
        defaults.removeObject(forKey: "adapter")
        scanForAdapters()
    }

    private func connectionFailed(_ reason: ConnectionIssue) {
        guard source == .obd else { return }
        if state == .offline || state == .connecting {
            recorder.check(.bluetooth, false, reason.localizedDescription)
        } else if state == .detecting {
            recorder.check(.setup, false, reason.localizedDescription)
        } else if tireScan == .reading {
            recorder.check(.tires, false, "Scan interrupted")
        }
        let engineSilent = reason == .ignition || reason == .noReply
        // Stop all serial traffic when parked. With the existing BLE link left idle, iOS
        // can still report departure without repeatedly waking the CX by reconnecting.
        let waitForDeparture = canConnectInBackground && engineSilent && (inBackground || retried)
        stop(reason, waitForDeparture: waitForDeparture)
        if reason == .interrupted, adapterID != nil {
            // Wait once for the saved CX. Repeated drops while parked must not wake it again.
            guard !waitingForReturn else { return }
            recorder.log(.session, "Waiting for adapter to return")
            waitingForReturn = true
            beginScan()
            return
        }
        guard !inBackground, !retried,
            [.ignition, .noReply, .timeout, .interrupted].contains(reason)
        else { return }
        retried = true
        recorder.log(.session, "Retry in 5 seconds")
        retryScheduled = true
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.beginScan()
        }
    }

    func select(_ source: Source) {
        guard source != self.source else { return }
        if source == .simulation { recorder.stop("Switched to simulation") }
        stop()
        simulatedFault = false
        simulatedWarnings = false
        self.source = source
        activate()
    }

    func stop(_ reason: ConnectionIssue? = nil, waitForDeparture: Bool = false) {
        recorder.log(
            .session, waitForDeparture ? "Polling stopped" : "Disconnected",
            reason?.localizedDescription)
        saveHistory()
        saveSnapshot(final: true)
        alertMonitor = AlertMonitor()
        identity = VehicleIdentity()
        savedVehicle = nil
        connectedProfile = nil
        estimate = RangeEstimate()
        latestSnapshot = nil
        lastSave = nil
        task?.cancel()
        task = nil
        retryScheduled = false
        expiry?.cancel()
        expiry = nil
        if !waitForDeparture { adapter.close() }
        engineID = nil
        stoppedSince = nil
        state = .offline
        issue = reason
        readings.removeAll()
        additional.removeAll()
        diagnostics = Diagnostics()
        clearVehicleReadings()
        supported.removeAll()
        scanningCodes = false
        scanRequested = false
    }

    func scanForAdapters() {
        retried = false
        waitingForReturn = false
        beginScan()
    }

    private func beginScan() {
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

    func setSimulatedWarnings(_ enabled: Bool) {
        guard source == .simulation else { return }
        simulatedWarnings = enabled
        warningLights = Drive.warnings(enabled: enabled)
    }

    private func configure(_ metrics: [Metric]) {
        supported = Set(metrics)
        readings = Dictionary(uniqueKeysWithValues: metrics.map { ($0, Reading()) })
        resetTrip()
    }

    private func simulate() {
        stop()
        state = .simulation
        identity = Drive.identity
        configure(Metric.sensors + [.transmissionTemperature, .tirePressure, .gear])
        additional = Drive.additional
        refreshDiagnostics()
        #if DEBUG
            // Keep captures reproducible, including history, without pausing mid-transition.
            if ProcessInfo.processInfo.arguments.contains("-UITesting") {
                let start = Date.now.addingTimeInterval(-140)
                for t in 0...140 {
                    sampleSimulation(seconds: Double(t), at: start.addingTimeInterval(Double(t)))
                }
                return
            }
        #endif
        let start = ContinuousClock.now
        sampleSimulation(seconds: 0, at: .now)
        showSimulationPreview()
        task = Task { [weak self] in
            while self != nil {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                let duration = start.duration(to: .now).components
                let t = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
                self?.sampleSimulation(seconds: t, at: .now)
            }
        }
    }

    func sampleSimulation(seconds: Double, at date: Date) {
        guard state == .simulation else { return }
        let drive = preferences.drive
        for (metric, value) in drive.readings(seconds: seconds) {
            readings[metric]?.record(value, at: date)
        }
        gear = drive == .idle ? .park : .drive
        readings[.transmissionTemperature]?.record(76 + 6 * sin(seconds / 52), at: date)
        if tires == nil || date.timeIntervalSince(tires?.date ?? .distantPast) >= 60 {
            var sample = Drive.tires(at: date)
            if let tires { sample.order = tires.order }
            tires = sample
            tireScan = .complete
        }
        warningLights = Drive.warnings(enabled: simulatedWarnings)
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
                if !Task.isCancelled {
                    let reason = error as? ConnectionIssue ?? .interrupted
                    recorder.failed(reason)
                    connectionFailed(reason)
                }
            }
        }
    }

    private func clearVehicleReadings() {
        gear = nil
        warningLights = nil
        tires = nil
        parkedScan = ParkedScan()
        tireScan = .idle
        nextSelector = .distantPast
        nextFluid = .distantPast
        nextWarnings = .distantPast
        for metric in Metric.allCases where metric.isToyota {
            supported.remove(metric)
            readings[metric] = nil
        }
    }

    var canReadTires: Bool {
        state == .live && canPollCamry && readings[.speed]?.value == 0
            && (gear == nil || gear == .park)
    }

    func requestTires() {
        if canReadTires && tireScan != .reading { tireScan = .requested }
    }

    func setTireOrder(_ order: [Int]?) {
        guard vehicle == .camry, var sample = tires, source == .simulation || canReadTires else {
            return
        }
        sample.order = order
        guard order == nil || sample.wheels != nil else { return }
        tires = sample
        guard source == .obd else { return }
        savedVehicle?.tireOrder = order
        history.save()
    }

    private func readSelector(_ reader: OBDReader) async throws {
        let selector = try await reader.gearSelector()
        guard canPollCamry else { return }
        recorder.check(.selector, selector != nil, selector?.name ?? "No valid reading")
        gear = selector
        if selector != nil { supported.insert(.gear) }
        nextSelector = Date.now.addingTimeInterval(selector == nil ? 10 : 0.75)
    }

    // Only a fresh speed reply can start this path. Confirm Park before switching protocols.
    private func checkParkedScan(_ reader: OBDReader, speed: Double) async throws {
        let automatic = parkedScan.checkSelector(speed: speed, at: .now)
        let manual = tireScan == .requested && !inBackground
        if tireScan == .requested { tireScan = .idle }
        guard speed == 0, automatic || manual else { return }
        if !manual && gear == nil && nextSelector > .now { return }
        try await readSelector(reader)
        guard canReadTires, gear == .park || (manual && !inBackground && gear == nil),
            let measured = readings[.speed]?.updatedAt, Date.now.timeIntervalSince(measured) < 3
        else { return }
        recorder.log(
            .session, manual ? "Manual tire scan" : "Automatic tire scan",
            inBackground ? "Background" : "Foreground")
        parkedScan.started()
        tireScan = .reading
        var sample = try await reader.readTires()
        try Task.checkCancellation()
        guard canPollCamry else { return }
        tireScan = sample == nil ? .unavailable : .complete
        sample?.order = savedVehicle?.tireOrder ?? tires?.order
        guard let sample else {
            recorder.check(.tires, false, "No valid pressure readings")
            return
        }
        tires = sample
        supported.insert(.tirePressure)
        savedVehicle?.lastTires = sample
        history.save()
        let pressures = (sample.wheels ?? sample.sensors).compactMap(\.kPa)
        recorder.check(.tires, pressures.count >= 4, "\(pressures.count) sensors reporting")
        if recorder.active != nil { recorder.log(.decoded, "Tires", sample.summary(psi: false)) }
        recordAlert(.pressure, pressures.min(), complete: pressures.count >= 4)
        captureSnapshot()
    }

    private func pollCamry(_ reader: OBDReader) async throws {
        let due = min(nextSelector, nextFluid, nextWarnings)
        guard due <= .now else { return }
        if due == nextSelector {
            try await readSelector(reader)
        } else if due == nextFluid {
            let temperature = try await reader.transmissionTemperature()
            guard vehicle == .camry else { return }
            recorder.check(
                .fluid, temperature != nil, temperature == nil ? "No valid reading" : "Received")
            if let temperature { recorder.log(.decoded, "Transmission °C", String(temperature)) }
            if temperature != nil, supported.insert(.transmissionTemperature).inserted {
                readings[.transmissionTemperature] = Reading()
            }
            readings[.transmissionTemperature]?.record(temperature)
            nextFluid = Date.now.addingTimeInterval(temperature == nil ? 60 : 8)
        } else {
            let warnings = try await reader.warningLights()
            guard vehicle == .camry else { return }
            recorder.check(
                .lamps, warnings != nil, warnings == nil ? "No valid reading" : "Received")
            if let warnings {
                recorder.log(
                    .decoded, "Lights",
                    "ABS \(warnings.abs) brake \(warnings.brake) slip \(warnings.slip)")
            }
            warningLights = warnings
            captureSnapshot()
            nextWarnings = Date.now.addingTimeInterval(warnings == nil ? 60 : 5)
        }
    }

    func recordSensor(_ metric: Metric, value: Double?, at now: Date = .now) {
        guard let reading = readings[metric] else { return }
        reading.record(value, at: now)
        if metric == .speed || metric == .fuel || metric == .fuelRate
            || (metric == .airFlow && usesAirFlow)
        {
            updateTrip(at: now)
        }
    }

    private var engineOrVehicleMoving: Bool {
        let running =
            readings[.rpm]?.value
            ?? readings[usesAirFlow ? .airFlow : .fuelRate]?.value
        return (running ?? 0) > 0 || (readings[.speed]?.value ?? 0) > 0
    }

    func shouldEndBackgroundTrip(at now: Date = .now) -> Bool {
        guard inBackground, !engineOrVehicleMoving else {
            stoppedSince = nil
            return false
        }
        guard let stoppedSince else {
            stoppedSince = now
            return false
        }
        return now.timeIntervalSince(stoppedSince) >= 30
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
        recorder.log(
            .alert, "Notifications",
            notifications?.authorized == true ? "Authorized" : "Not authorized")
        engineID = reader.ecu
        configure(reader.parameters.map(\.metric))
        additional = reader.additionalParameters
        // Clear stale values even if the adapter is busy or a request stalls.
        expiry = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                let now = Date.now
                if now.timeIntervalSince(nextSelector) > 3 { gear = nil }
                if now.timeIntervalSince(nextWarnings) > 10 { warningLights = nil }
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
                diagnostics = update
                recorder.scanned(update)
                recordEngineAlert()
                captureSnapshot()
                scanningCodes = false
                schedule.recorded(1)
            }
            if state == .live, reader.supported.contains(1),
                schedule.needsReadiness(inBackground: inBackground, alerts: preferences.alerts)
            {
                let bytes = try await reader.current(1)
                try Task.checkCancellation()
                diagnostics.readiness = bytes.flatMap(OBD.readiness)
                recordEngineAlert()
                captureSnapshot()
                schedule.recorded(1)
            }
            let next: OBD.Parameter?
            if inBackground {
                next = schedule.nextInBackground(
                    usesAirFlow: usesAirFlow, alerts: preferences.alerts)
            } else {
                next = schedule.next(
                    widgets: preferences.widgets.map(\.metric), detail: focusedMetric)
            }
            guard let parameter = next else { throw ConnectionIssue.ignition }
            let backgroundRead = inBackground
            let bytes = try await reader.current(parameter.pid)
            try Task.checkCancellation()
            schedule.recorded(parameter.pid)
            let value = bytes.flatMap(parameter.decode)
            if recorder.active != nil {
                recorder.reading(
                    parameter.metric, value: value, background: backgroundRead && inBackground,
                    usingAirFlow: usesAirFlow)
            }
            recordSensor(parameter.metric, value: value)
            if value != nil {
                misses = 0
                if waitingForReturn && engineOrVehicleMoving { waitingForReturn = false }
                if state != .live {
                    state = .live
                    clearSimulationPreview()
                    refreshDiagnostics()
                }
                if parameter.metric == .fuel { recordAlert(.fuel, value) }
                if parameter.metric == .coolant { recordAlert(.coolant, value) }
                captureSnapshot()
                if samples >= 12 {
                    retried = false
                    saveSnapshot()
                }
            } else {
                misses += 1
                if misses >= 6 { throw ConnectionIssue.noReply }
            }
            samples += 1
            if shouldEndBackgroundTrip() { throw ConnectionIssue.ignition }
            if canPollCamry, parameter.metric == .speed, let value {
                try await checkParkedScan(reader, speed: value)
            }
            if inBackground {
                try await Task.sleep(for: .milliseconds(500))
                continue
            }
            if canPollCamry, value != nil, samples.isMultiple(of: 3) {
                try await pollCamry(reader)
            }
            // Extra parameters are only needed in Diagnostics. Keep polling the instruments between them.
            if !inBackground, showingDiagnostics, !additional.isEmpty, samples.isMultiple(of: 3) {
                let index = extraIndex % additional.count
                let pid = additional[index].id
                let data = try await reader.current(pid)
                try Task.checkCancellation()
                if showingDiagnostics { additional[index].record(data) }
                extraIndex += 1
            }
        }
    }
}
