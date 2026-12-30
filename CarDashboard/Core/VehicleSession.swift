import Foundation
import SwiftData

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
    let adapter: AdapterConnection
    var obd = OBDSession()
    let fuelPrices = FuelPriceLookup()
    private(set) var identity = VehicleIdentity()
    private(set) var savedVehicle: SavedVehicle?
    private var connectedProfile: Vehicle?
    private(set) var lastSeen: Date?
    private var knownCapabilities: VehicleCapabilities?
    var viewingSaved: Bool { lastSeen != nil }
    var hasDashboard: Bool { state == .live || state == .simulation || viewingSaved }
    var canSelectSaved: Bool { !isSimulation && (state == .offline || state == .connecting) }
    var isSimulation: Bool { source == .simulation }
    let notifications: AlertNotifications?
    var alertMonitor = AlertMonitor()
    var serviceCounterMiles: Int?
    var serviceChecked = false
    var simulatedOilChange: Date?
    var simulatedGenerated = false
    private var originalFuel: Double?

    var vehicle: Vehicle {
        isSimulation
            ? Drive.vehicle
            : connectedProfile ?? savedVehicle?.vehicle ?? preferences.vehicle ?? .generic
    }

    @ObservationIgnored private var lastCheckpoint = Date.distantPast
    @ObservationIgnored private var trip = Trip()
    private(set) var estimate = RangeEstimate()
    var rangeBasis: RangeEstimate.Basis { estimate.basis }
    private let widget: WidgetStore?

    var usesAirFlow: Bool {
        vehicle.profile.estimatesFuelFromAirFlow && !supported.contains(.fuelRate)
            && supported.contains(.airFlow)
    }

    func selectVehicle(_ vehicle: Vehicle) {
        guard !isSimulation, !viewingSaved, vehicle != .sample, vehicle != self.vehicle else {
            return
        }
        recorder.log(.session, "Selected profile", vehicle.rawValue)
        widget?.clear()
        if identity.vin != nil {
            connectedProfile = vehicle
            savedVehicle?.profile = vehicle.rawValue
            savedVehicle?.lastState = nil
        } else {
            preferences.vehicle = vehicle
            estimate = RangeEstimate()
        }
        resetAlerts(Set(VehicleAlert.allCases.filter { $0 != .engine }), for: savedVehicle)
        resetVehicleReadings()
        if obd.engineID != nil {
            obd.configure(for: vehicle, adapter: adapter)
            knownCapabilities = obd.capabilities
            for metric in supported where !metric.isCalculated && !obd.standard.contains(metric) {
                supported.remove(metric)
                readings[metric] = nil
            }
        }
        resetTrip()
        for metric in [Metric.fuel, .coolant, .oil] { evaluateMeasurement(metric) }
        evaluateService()
        captureSnapshot()
    }

    // Match the incoming identity before accepting a single sample from the new source.
    // A missing VIN cannot associate a drive with the car we happened to be looking at.
    func identify(_ info: VehicleIdentity) {
        guard !isSimulation else { return }
        clearDisplay()
        identity = info
        let saved = info.vin.flatMap(history.match)
        if let saved { history.selected = saved }
        loadSettings(for: saved)
        alertMonitor.notified = Set(
            (saved?.notifiedAlerts ?? []).compactMap(VehicleAlert.init(rawValue:)))
        connectedProfile = info.vin.map { saved?.vehicle ?? $0.vehicle ?? .generic }
        lastCheckpoint = .now
        if let widget, saved == nil || widget.vehicleKey != saved?.key {
            widget.clear()
        }
    }

    private func loadSettings(for saved: SavedVehicle?) {
        savedVehicle = saved
        let selection = saved?.settings ?? Preferences.load(from: defaults).vehicleSettings
        if let saved, saved.settings == nil {
            saved.settings = selection
            history.save()
        }
        if preferences.vehicleSettings != selection { preferences.vehicleSettings = selection }
        estimate = RangeEstimate(distance: saved?.distance ?? 0, fuel: saved?.fuel ?? 0)
    }

    private func saveHistory() {
        guard state == .live, !isSimulation, let savedVehicle, identity.vin != nil else { return }
        savedVehicle.distance = estimate.distance
        savedVehicle.fuel = estimate.fuel
        savedVehicle.lastState = VehicleState(session: self)
        history.save()
    }

    func selectSaved(_ saved: SavedVehicle) {
        guard canSelectSaved, history.vehicles.contains(where: { $0 === saved }),
            saved !== savedVehicle
        else { return }
        history.selected = saved
        restoreSelection()
    }

    private func restoreSelection() {
        clearDisplay()
        guard !isSimulation else { return }
        let selected = history.selected
        loadSettings(for: selected)
        guard let selected else { return }
        var saved = selected.lastState
        if saved == nil, let summary = widget?.savedSnapshot(for: selected.key) {
            saved = VehicleState(summary: summary)
            selected.lastState = saved
            history.save()
        }
        lastSeen = saved?.date ?? selected.lastTires?.date
        if let saved {
            knownCapabilities = saved.capabilities
            diagnostics = saved.diagnostics
            gear = saved.gear
            warningLights = saved.lights
            serviceCounterMiles = saved.serviceCounterMiles
            alertMonitor = AlertMonitor(active: saved.alarms)
            additional = saved.additional
            supported = Set(saved.samples.keys)
            if gear != nil { supported.insert(.gear) }
            for (metric, sample) in saved.samples {
                let reading = Reading()
                reading.record(sample.value, at: sample.date)
                readings[metric] = reading
            }
            if supported.contains(.fuel) {
                enableTankReadings()
                if let level = saved.samples[.fuel], readings[.fuelRemaining]?.value == nil {
                    let remaining = Trip.remaining(level: level.value, capacity: vehicle.tankLiters)
                    readings[.fuelRemaining]?.record(remaining, at: level.date)
                    if readings[.estimatedRange]?.value == nil {
                        readings[.estimatedRange]?.record(
                            estimate.kilometers(remaining: remaining, vehicle: vehicle),
                            at: level.date)
                    }
                }
            }
            if supported.contains(.tripFuel) {
                supported.insert(.tripCost)
                readings[.tripCost] = Reading()
            }
            updateCosts(at: saved.date)
        }
        if selected.lastTires != nil {
            supported.insert(.tirePressure)
            // Older installs saved tire scans before they saved dashboard warnings.
            if saved == nil { evaluateTires() }
        }
        if viewingSaved { evaluateService() }
        showSavedSummary()
    }

    func showSavedSummary() {
        guard let savedVehicle, let widget else { return }
        let summary = lastSeen.flatMap { makeSnapshot(name: vehicle.name, at: $0) }
        widget.showSaved(summary, for: savedVehicle.key)
    }

    func forgetVehicle(_ saved: SavedVehicle) {
        guard !isSimulation, history.vehicles.contains(where: { $0 === saved }) else { return }
        if widget?.vehicleKey == saved.key { widget?.clear() }
        let current = savedVehicle === saved
        if current { savedVehicle = nil }
        history.remove(saved)
        guard current else { return }
        if canSelectSaved {
            restoreSelection()
        } else {
            alertMonitor = AlertMonitor()
            loadSettings(for: nil)
            serviceCounterMiles = nil
            serviceChecked = false
            tires?.order = nil
            for metric in [Metric.fuel, .coolant, .oil, .transmissionTemperature] {
                evaluateMeasurement(metric)
            }
            resetTrip()
        }
    }

    func resetTrip() {
        trip = Trip()
        widget?.resetTrip()
        for metric in Metric.calculated {
            supported.remove(metric)
            readings[metric] = nil
        }
        if supported.contains(.speed) { supported.insert(.tripDistance) }
        if supported.contains(.fuelRate) || usesAirFlow {
            supported.formUnion([.tripFuel, .tripCost])
            if supported.contains(.speed) { supported.insert(.economy) }
        }
        for metric in supported where metric.isCalculated { readings[metric] = Reading() }
        if supported.contains(.fuel) { enableTankReadings() }
        if let time = readings[.fuel]?.updatedAt {
            updateRange(consumed: 0, at: time)
            updateCosts(at: time)
        }
    }

    private func enableTankReadings() {
        guard vehicle.tankLiters != nil else { return }
        var metrics: [Metric] = [.fuelRemaining, .fillCost]
        if vehicle.ratedKmPerLiter != nil { metrics.append(.estimatedRange) }
        for metric in metrics where supported.insert(metric).inserted {
            readings[metric] = Reading()
        }
    }

    func updateTrip(at now: Date = .now) {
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
        readings[.tripDistance]?.record(speed == nil ? nil : trip.distance, at: now)
        readings[.tripFuel]?.record(rate == nil ? nil : trip.fuel, at: now)
        updateCosts(at: now)
        readings[.economy]?.record(speed == nil || rate == nil ? nil : trip.economy, at: now)
        if savedVehicle != nil, now.timeIntervalSince(lastCheckpoint) >= 60 {
            saveHistory()
            lastCheckpoint = now
        }
    }

    private var litersToFill: Double? {
        guard let capacity = vehicle.tankLiters, let remaining = readings[.fuelRemaining]?.value
        else { return nil }
        return max(0, capacity - remaining)
    }

    private func updateCosts(at now: Date) {
        let price = preferences.effectivePricePerLiter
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

    func setTireTarget(_ target: SavedVehicle.TireTarget, for saved: SavedVehicle) {
        guard !isSimulation, history.vehicles.contains(where: { $0 === saved }),
            saved.tireTarget != target
        else { return }
        let previous = saved.targetPSI
        let profile = saved.vehicle.profile
        switch target {
        case .unset:
            saved.wheelInches = nil
            saved.coldTirePSI = nil
        case .wheel(let inches):
            guard profile.wheels.contains(where: { $0.inches == inches }) else { return }
            saved.wheelInches = inches
            saved.coldTirePSI = nil
        case .manual(let psi):
            guard profile.coldTireKPa(psi) != nil else { return }
            saved.wheelInches = nil
            saved.coldTirePSI = psi
        }
        guard previous != saved.targetPSI else {
            history.save()
            return
        }
        resetAlerts([.pressure], for: saved)
        if saved === savedVehicle {
            evaluateTires()
            captureSnapshot()
        }
    }

    func resetAlerts(_ changed: Set<VehicleAlert>, for saved: SavedVehicle?) {
        if let saved {
            saved.notifiedAlerts?.removeAll { key in changed.contains { $0.rawValue == key } }
            history.save()
        }
        if saved === savedVehicle {
            alertMonitor.reset(changed)
            recordSettings()
        }
    }

    func saveWidget() { widget?.save() }

    func captureSnapshot() {
        if viewingSaved, let savedVehicle {
            if var saved = savedVehicle.lastState, saved.alarms != Set(activeAlarms) {
                saved.alarms = Set(activeAlarms)
                savedVehicle.lastState = saved
                history.save()
            }
            showSavedSummary()
            return
        }
        guard !isSimulation, state == .live else { return }
        widget?.capture(warnings: activeWarnings, vehicleKey: savedVehicle?.key) { date in
            makeSnapshot(name: vehicle.name, at: date)
        }
    }

    func makeSnapshot(name: String, at date: Date) -> VehicleSnapshot? {
        let distance = readings[.tripDistance]?.value
        let fuel = readings[.fuel]?.value
        let warnings = activeWarnings
        guard distance != nil || fuel != nil || !warnings.isEmpty || diagnostics.readiness != nil
        else { return nil }
        var snapshot = VehicleSnapshot(
            date: date, name: name, fuelPercent: fuel,
            distanceUnit: Metric.tripDistance.unit(units), warnings: warnings,
            fuelLevel: readingLevel(.fuel),
            trip: .init(
                rangeKilometers: readings[.estimatedRange]?.value, distanceKilometers: distance,
                litersToFill: litersToFill, litersUsed: readings[.tripFuel]?.value))
        snapshot.apply(units, price: preferences.effectivePricePerLiter)
        return snapshot
    }

    private func showSimulationPreview() {
        guard state == .simulation else { return }
        widget?.showPreview(makeSnapshot(name: "Simulation", at: .now))
    }

    private let defaults: UserDefaults
    private(set) var units: DisplayUnits
    var preferences: Preferences {
        didSet {
            var global = preferences
            if savedVehicle != nil || isSimulation {
                global.vehicleSettings = Preferences.load(from: defaults).vehicleSettings
                if let savedVehicle, !isSimulation,
                    preferences.vehicleSettings != oldValue.vehicleSettings,
                    savedVehicle.settings != preferences.vehicleSettings
                {
                    savedVehicle.settings = preferences.vehicleSettings
                    history.save()
                }
            }
            global.save(to: defaults)
            if preferences.alerts != oldValue.alerts
                || preferences.alarmLimits != oldValue.alarmLimits
            {
                recordSettings()
            }
            if preferences.color != oldValue.color || preferences.appearance != oldValue.appearance
            {
                widget?.updateAppearance(preferences)
            }
            refreshUnits(
                priceChanged: preferences.effectivePricePerLiter != oldValue.effectivePricePerLiter)
        }
    }

    func refreshUnits(for locale: Locale = .current, priceChanged: Bool = false) {
        let updated = preferences.displayUnits(for: locale)
        guard units != updated || priceChanged else { return }
        units = updated
        if priceChanged {
            for metric in supported where metric.usesFuelPrice { readings[metric] = Reading() }
            updateCosts(at: lastSeen ?? .now)
        }
        widget?.updateSummary(units: units, price: preferences.effectivePricePerLiter)
    }

    private(set) var source: Source
    private(set) var state = ConnectionState.offline
    var issue: ConnectionIssue? { adapter.issue }
    var adapterID: UUID? { adapter.savedID }
    @ObservationIgnored private(set) var inBackground = false
    @ObservationIgnored private var stoppedSince: Date?
    var canConnectInBackground: Bool {
        adapter.supportsBackground && adapterID != nil
    }
    var retryScheduled: Bool { adapter.retryScheduled }
    var canRetryConnection: Bool {
        source == .obd && state == .offline && adapter.canRetry
    }
    var connectionTitle: String { adapter.status ?? state.rawValue }
    private(set) var diagnostics = Diagnostics()
    private(set) var supported: Set<Metric> = []
    private(set) var attempted: Set<Metric> = []
    private(set) var checkedLamps = false
    private(set) var readings: [Metric: Reading] = [:]
    private(set) var additional: [ExtraReading] = []
    private(set) var scanningCodes = false
    private(set) var simulatedFault = false
    var simulatedWarnings: Bool { isSimulation && warningLights?.values.contains(true) == true }
    private(set) var gear: GearSelector?
    @ObservationIgnored private(set) var lastGear: GearSelector?
    @ObservationIgnored private(set) var lastLights: WarningLights?
    @ObservationIgnored private(set) var lastExtra: [String: String] = [:]
    private(set) var warningLights: WarningLights?
    private(set) var tires: TireSample?
    enum TireScanState: Equatable {
        case idle, requested, reading, complete
        case unavailable(TireScanIssue)
    }
    var tireScan = TireScanState.idle
    var checkResults: [DiscoveryStep: FeatureStatus] = [:]
    var unverifiedIndicators: Set<VehicleAlert> = []
    var capabilities: VehicleCapabilities {
        if isSimulation { return Drive.capabilities }
        if let knownCapabilities { return knownCapabilities }
        return OBDSession.available(for: vehicle, adapter: adapter)
    }

    func offers(_ metric: Metric) -> Bool {
        supported.contains(metric)
            || (!metric.isCalculated && capabilities.metrics.contains(metric))
    }

    var sensorAlarms: [VehicleAlert] {
        let available = capabilities.sensorAlarms
        return VehicleAlert.sensors.filter { available.contains($0) || sensorState($0) != nil }
    }

    var offersWarningLights: Bool { sensorAlarms.contains { $0 != .engine } }

    var displayedTires: TireSample? {
        if let tires { return tires }
        guard !isSimulation, offers(.tirePressure) else { return nil }
        return savedVehicle?.lastTires
    }

    var focusedMetric: Metric?
    var showingDiagnostics = false {
        didSet {
            if !showingDiagnostics && state == .live {
                for index in additional.indices { additional[index].value = nil }
            }
        }
    }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored var expiry: Task<Void, Never>?
    @ObservationIgnored var scanRequested = false

    init(
        defaults: UserDefaults = .standard, source: Source = .obd, snapshotURL: URL? = nil,
        historyStore: ModelContainer? = nil, notifications: AlertNotifications? = nil,
        recorder: SessionRecorder = SessionRecorder(),
        adapter transport: (any OBDAdapter)? = nil
    ) {
        self.recorder = recorder
        let transport = transport ?? CXConnection()
        adapter = AdapterConnection(transport: transport, defaults: defaults, recorder: recorder)
        self.notifications = notifications
        history = VehicleHistory(store: historyStore, defaults: defaults)
        widget = snapshotURL.map { WidgetStore(url: $0, defaults: defaults) }
        self.defaults = defaults
        let saved = Preferences.load(from: defaults)
        preferences = saved
        units = saved.displayUnits()
        self.source = source
        transport.onEvent = { [weak self] event in self?.handle(event) }
        if !isSimulation { restoreSelection() }
        widget?.updateSummary(units: units, price: preferences.effectivePricePerLiter)
        widget?.updateAppearance(preferences)
    }

    private func handle(_ event: AdapterEvent) {
        guard source == .obd else { return }
        switch event {
        case .radioPower(let enabled):
            if !enabled { endTrip() }
            adapter.radioPower(enabled)
        case .connecting:
            if state == .offline { state = .connecting }
        case .ready(let id):
            guard state == .connecting else { return }
            guard !inBackground || (canConnectInBackground && id == adapterID) else {
                stop()
                return
            }
            if let adapterID, adapterID != id { widget?.clear() }
            adapter.remember(id)
            startOBD()
        case .failed(let reason):
            connectionFailed(reason)
        }
    }

    func recordSettings() {
        recorder.settings(
            alerts, background: canConnectInBackground,
            authorized: notifications?.authorized == true)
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
        if !isSimulation { widget?.clearPreview() }
        if state == .live && savedVehicle?.oilChangedAt != nil {
            evaluateService()
            captureSnapshot()
        }
        guard state == .offline, !adapter.scanning, !retryScheduled else { return }
        if source == .simulation {
            simulate()
        } else {
            scanForAdapters()
        }
    }

    func suspend() {
        inBackground = true
        recorder.log(
            .session, "Background",
            canConnectInBackground ? "Trip polling enabled" : "No background connection")
        recorder.discovery?.cancelChecks()
        if tireScan == .requested { tireScan = .idle }
        if source == .simulation {
            guard state == .simulation else { return }
            showSimulationPreview()
            stop()
            source = .obd
            restoreSelection()
            simulatedFault = false
            if canConnectInBackground { scanForAdapters() }
        } else if canConnectInBackground {
            // Keep both a pending connection and an active trip across app switches.
            saveHistory()
            widget?.save(final: true)
        } else {
            stop()
        }
    }

    func forgetAdapter() {
        stop()
        if savedVehicle == nil { widget?.clear() }
        adapter.forget()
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
        endTrip()
        adapter.recover(
            from: reason, inBackground: inBackground, allowBackground: canConnectInBackground)
    }

    func select(_ source: Source) {
        guard source != self.source else { return }
        if source == .simulation { recorder.stop("Switched to simulation") }
        stop()
        simulatedFault = false
        self.source = source
        if !isSimulation { restoreSelection() }
        activate()
    }

    func stop(_ reason: ConnectionIssue? = nil) {
        endTrip()
        adapter.disconnect(reason)
    }

    private func endTrip() {
        if state == .live, recorder.completedFeatures != nil {
            let results = featureSections
            recorder.completedFeatures = { results }
        }
        saveHistory()
        widget?.save(final: true)
        widget?.resetTrip()
        task?.cancel()
        task = nil
        expiry?.cancel()
        expiry = nil
        obd = OBDSession()
        stoppedSince = nil
        state = .offline
        if isSimulation {
            clearDisplay()
        } else if !viewingSaved {
            restoreSelection()
        }
    }

    private func clearDisplay() {
        alertMonitor = AlertMonitor()
        identity = VehicleIdentity()
        savedVehicle = nil
        connectedProfile = nil
        lastSeen = nil
        knownCapabilities = nil
        estimate = RangeEstimate()
        trip = Trip()
        readings.removeAll()
        additional.removeAll()
        diagnostics = Diagnostics()
        resetVehicleReadings()
        supported.removeAll()
        scanningCodes = false
        scanRequested = false
    }

    func scanForAdapters() {
        guard source == .obd, !inBackground || canConnectInBackground else { return }
        stop()
        adapter.scan()
    }

    func connect(_ device: AdapterDevice) {
        guard source == .obd, state == .offline, !inBackground else { return }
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
        guard state == .simulation else { return }
        warningLights = Drive.warnings(enabled: enabled)
    }

    func setSimulatedLight(_ alarm: VehicleAlert, enabled: Bool) {
        guard state == .simulation, alarm.isSensor, alarm != .engine else { return }
        warningLights?[alarm] = enabled
    }

    func simulateGeneratedAlarms(_ enabled: Bool) {
        guard state == .simulation, simulatedGenerated != enabled else { return }
        if enabled {
            originalFuel = readings[.fuel]?.value
        } else {
            readings[.fuel]?.record(originalFuel)
        }
        simulatedGenerated = enabled
        evaluateService()
        var sample = Drive.tires(at: .now, low: enabled)
        sample.order = tires?.order
        tires = sample
        evaluateTires()
        sampleSimulation(seconds: 0, at: .now)
    }

    /// Source-independent input boundary. Known measurements can appear immediately.
    /// Optional measurements become supported only on their first successful reply.
    func configure(
        _ metrics: [Metric], capabilities: VehicleCapabilities, extra: [ExtraReading] = []
    ) {
        knownCapabilities = capabilities
        additional = extra
        supported = Set(metrics)
        attempted.removeAll()
        readings = Dictionary(uniqueKeysWithValues: metrics.map { ($0, Reading()) })
        resetTrip()
    }

    // Previews use the same setup with a fixed sample instead of running a timer.
    func prepareSimulation() {
        guard source == .simulation else { return }
        stop()
        state = .simulation
        preferences.vehicleSettings = VehicleSettings()
        identity = Drive.identity
        warningLights = Drive.warnings(enabled: false)
        configure(Drive.metrics, capabilities: Drive.capabilities, extra: Drive.additional)
        refreshDiagnostics()
    }

    private func simulate() {
        prepareSimulation()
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
            var sample = Drive.tires(at: date, low: simulatedGenerated)
            if let tires { sample.order = tires.order }
            tires = sample
            tireScan = .complete
        }
        if simulatedGenerated {
            readings[.fuel]?.record(8, at: date)
            readings[.coolant]?.record(112, at: date)
        }
        updateTrip(at: date)
        evaluateMeasurement(.fuel, at: date)
        evaluateMeasurement(.coolant, at: date)
        evaluateMeasurement(.oil, at: date)
        evaluateMeasurement(.voltage, at: date)
        evaluateMeasurement(.transmissionTemperature, at: date)
    }

    private func startOBD() {
        guard state == .connecting else { return }
        state = .detecting
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try await poll(using: adapter.reader())
            } catch {
                if !Task.isCancelled {
                    let reason = error as? ConnectionIssue ?? .interrupted
                    recorder.failed(reason)
                    connectionFailed(reason)
                }
            }
        }
    }

    private func resetVehicleReadings() {
        gear = nil
        attempted.removeAll()
        checkedLamps = false
        lastGear = nil
        lastLights = nil
        lastExtra = [:]
        warningLights = nil
        tires = nil
        tireScan = .idle
        checkResults.removeAll()
        unverifiedIndicators.removeAll()
        recorder.discovery?.resetConnection()
        serviceCounterMiles = nil
        serviceChecked = false
        simulatedOilChange = nil
        simulatedGenerated = false
        originalFuel = nil
    }

    var canReadTires: Bool {
        state == .live && offers(.tirePressure) && readings[.speed]?.value == 0
            && (gear == nil || gear == .park)
    }

    func requestTires() {
        if canReadTires && tireScan != .reading { tireScan = .requested }
    }

    func canEditTireOrder(for saved: SavedVehicle?) -> Bool {
        guard let saved else { return tires != nil && (source == .simulation || canReadTires) }
        guard !isSimulation, history.vehicles.contains(where: { $0 === saved }) else {
            return false
        }
        return state != .live || (readings[.speed]?.value == 0 && (gear == nil || gear == .park))
    }

    func setTireOrder(_ order: [Int]?, for saved: SavedVehicle? = nil) {
        guard canEditTireOrder(for: saved) else { return }
        if let order {
            let slots = saved.map { $0.tireSensorIDs } ?? tires?.sensors.map(\.id) ?? []
            guard order.count == 4, Set(order).count == 4, order.allSatisfy(slots.contains)
            else { return }
        }
        // Only copy the mapping into the active session, never an older pressure sample.
        if saved == nil || saved === savedVehicle { tires?.order = order }
        guard !isSimulation, let target = saved ?? savedVehicle else { return }
        target.tireOrder = order
        history.save()
    }

    @discardableResult
    func recordTires(_ reading: TireSample) -> Int {
        guard state == .live || state == .simulation else { return 0 }
        var sample = reading
        sample.order = savedVehicle?.tireOrder ?? tires?.order
        tires = sample
        supported.insert(.tirePressure)
        let count = sample.pressures.count
        if let savedVehicle, count >= 4 || (savedVehicle.lastTires?.pressures.count ?? 0) < 4 {
            savedVehicle.lastTires = sample
            history.save()
        }
        let report = count == 1 ? "1 sensor reporting" : "\(count) sensors reporting"
        recorder.check(.tires, count >= 4, report)
        if recorder.capturing { recorder.log(.decoded, "Tires", sample.summary(.kPa)) }
        evaluateTires()
        captureSnapshot()
        return count
    }

    func recordGear(_ selector: GearSelector?) {
        guard !viewingSaved else { return }
        if !attempted.contains(.gear) { attempted.insert(.gear) }
        gear = selector
        if let selector {
            lastGear = selector
            supported.insert(.gear)
        }
    }

    func recordLights(_ lights: WarningLights?) {
        guard !viewingSaved else { return }
        checkedLamps = true
        warningLights = lights?.filter { $0.key.isSensor }
        if let warningLights {
            lastLights = (lastLights ?? [:]).merging(warningLights) { _, current in current }
            for (alarm, on) in warningLights {
                recordAlert(alarm, on ? 1 : 0)
            }
        }
        captureSnapshot()
    }

    func receive(_ metric: Metric, value: Double?, at date: Date = .now) {
        guard !isSimulation, !viewingSaved, knownCapabilities?.metrics.contains(metric) == true
        else { return }
        recordSensor(metric, value: value, at: date)
        guard value != nil else { return }
        if state != .live {
            state = .live
            widget?.clearPreview()
            refreshDiagnostics()
            evaluateService(at: date)
        }
        evaluateMeasurement(metric, at: date)
        captureSnapshot()
    }

    func receive(_ update: Diagnostics) {
        guard !viewingSaved else { return }
        diagnostics = update
        recordEngineAlert()
        captureSnapshot()
        scanningCodes = false
    }

    func receive(_ reading: ExtraReading, at index: Int) {
        guard !viewingSaved, additional.indices.contains(index), additional[index].id == reading.id
        else { return }
        additional[index] = reading
        if reading.value != nil { lastExtra[reading.id] = reading.value }
    }

    func recordSensor(_ metric: Metric, value: Double?, at now: Date = .now) {
        guard !viewingSaved, knownCapabilities?.metrics.contains(metric) == true else { return }
        if !attempted.contains(metric) { attempted.insert(metric) }
        if value != nil, !supported.contains(metric) {
            supported.insert(metric)
            readings[metric] = Reading()
            if metric == .fuel { enableTankReadings() }
        }
        guard let reading = readings[metric] else { return }
        reading.record(value, at: now)
        if metric == .speed || metric == .fuel || metric == .fuelRate
            || (metric == .airFlow && usesAirFlow)
        {
            updateTrip(at: now)
        }
    }

    var engineOrVehicleMoving: Bool {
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
}
