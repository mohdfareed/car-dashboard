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
    let fuelPrices = FuelPriceLookup()
    private(set) var identity = VehicleIdentity()
    private(set) var savedVehicle: SavedVehicle?
    private var connectedProfile: Vehicle?
    let notifications: AlertNotifications?
    var alertMonitor = AlertMonitor()
    var serviceCounterMiles: Int?
    var serviceChecked = false
    var simulatedOilChange: Date?
    var simulatedGenerated = false
    private var originalFuel: Double?

    var vehicle: Vehicle {
        source == .simulation ? Drive.vehicle : connectedProfile ?? preferences.vehicle ?? .generic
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
        guard source == .obd, vehicle != self.vehicle else { return }
        recorder.log(.session, "Selected profile", vehicle.rawValue)
        widget?.clear()
        if identity.vin != nil {
            connectedProfile = vehicle
            savedVehicle?.profile = vehicle.rawValue
        } else {
            preferences.vehicle = vehicle
            estimate = RangeEstimate()
        }
        resetAlerts(Set(VehicleAlert.allCases.filter { $0 != .engine }), for: savedVehicle)
        resetVehicleReadings()
        resetTrip()
        for metric in [Metric.fuel, .coolant, .oil] { evaluateMeasurement(metric) }
        evaluateService()
        captureSnapshot()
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
        if let widget, savedVehicle == nil || widget.vehicleKey != savedVehicle?.key {
            widget.clear()
        }
    }

    private func saveHistory() {
        guard source == .obd, let savedVehicle else { return }
        savedVehicle.distance = estimate.distance
        savedVehicle.fuel = estimate.fuel
        history.save()
    }

    func forgetVehicle(_ saved: SavedVehicle) {
        if widget?.vehicleKey == saved.key { widget?.clear() }
        if savedVehicle === saved {
            alertMonitor = AlertMonitor()
            savedVehicle = nil
            serviceCounterMiles = nil
            serviceChecked = false
            estimate = RangeEstimate()
            tires?.order = nil
            for metric in [Metric.fuel, .coolant, .oil, .transmissionTemperature] {
                evaluateMeasurement(metric)
            }
            resetTrip()
        }
        history.remove(saved)
    }

    func resetTrip() {
        trip = Trip()
        widget?.resetTrip()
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

    func setColdTirePSI(_ psi: Int?, for saved: SavedVehicle) {
        guard source == .obd, saved.coldTirePSI != psi,
            psi == nil || saved.vehicle.profile.coldTireKPa(psi) != nil
        else { return }
        saved.coldTirePSI = psi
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

    func captureSnapshot() {
        guard source == .obd, state == .live else { return }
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
            preferences.save(to: defaults)
            if preferences.alerts != oldValue.alerts
                || preferences.alarmLimits != oldValue.alarmLimits
                || preferences.connectInBackground != oldValue.connectInBackground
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
            updateCosts(at: .now)
        }
        widget?.updateSummary(units: units, price: preferences.effectivePricePerLiter)
    }

    private(set) var source: Source
    private(set) var state = ConnectionState.offline
    var issue: ConnectionIssue? { adapter.issue }
    var adapterID: UUID? { adapter.savedID }
    @ObservationIgnored private(set) var inBackground = false
    @ObservationIgnored private var stoppedSince: Date?
    private var canConnectInBackground: Bool {
        adapter.supportsBackground && adapterID != nil && preferences.connectInBackground
    }
    var retryScheduled: Bool { adapter.retryScheduled }
    var canRetryConnection: Bool {
        source == .obd && state == .offline && adapter.canRetry
    }
    var connectionTitle: String { adapter.status ?? state.rawValue }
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
    enum OdometerTest: Equatable {
        case idle, requested, reading, parkRequired
        case finished(OdometerReadings)
    }
    var odometerTest = OdometerTest.idle
    private var engineID: UInt16?
    private var advertised: Set<UInt8> = []
    private(set) var vehiclePolling: VehiclePolling?

    // Before detection the picker can describe the selected profile. Only a matched
    // engine gets a polling schedule. A successful read is still needed for 'supported'.
    private var vehicleRequests: VehicleRequests? {
        if engineID != nil { return vehiclePolling?.requests }
        return vehicle.profile.requests(adapter.features)
    }

    func offers(_ metric: Metric) -> Bool {
        if metric.isCalculated { return supported.contains(metric) }
        guard metric.isVehicleSpecific else { return true }
        if source == .simulation { return Drive.metrics.contains(metric) }
        return vehicleRequests?.includes(metric) == true
    }

    var offersWarningLights: Bool {
        source == .simulation || vehicleRequests?.lights != nil
    }

    var displayedTires: TireSample? {
        if let tires { return tires }
        guard source == .obd, offers(.tirePressure) else { return nil }
        return savedVehicle?.lastTires
    }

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
        recorder: SessionRecorder = SessionRecorder(),
        adapter transport: (any OBDAdapter)? = nil
    ) {
        self.recorder = recorder
        let transport = transport ?? CXConnection()
        adapter = AdapterConnection(transport: transport, defaults: defaults, recorder: recorder)
        self.notifications = notifications
        history = VehicleHistory(store: historyStore)
        widget = snapshotURL.map { WidgetStore(url: $0, defaults: defaults) }
        self.defaults = defaults
        let saved = Preferences.load(from: defaults)
        preferences = saved
        units = saved.displayUnits()
        self.source = source
        transport.onEvent = { [weak self] event in self?.handle(event) }
        widget?.updateSummary(units: units, price: preferences.effectivePricePerLiter)
        widget?.updateAppearance(preferences)
    }

    private func handle(_ event: AdapterEvent) {
        guard source == .obd else { return }
        switch event {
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

    private func recordSettings() {
        recorder.settings(
            alerts, background: preferences.connectInBackground,
            authorized: notifications?.authorized == true)
    }

    func startRecording(visit: DiscoveryVisit? = nil) {
        guard source == .obd, recorder.active == nil else { return }
        recorder.start(visit: visit)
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
            recorder.capabilities(advertised, extraCount: additional.count)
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
        if source == .obd { widget?.clearPreview() }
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
        inBackground = canConnectInBackground
        recorder.log(
            .session, "Background",
            inBackground ? "Trip polling enabled" : "No background connection")
        recorder.discovery?.interrupt()
        if tireScan == .requested { tireScan = .idle }
        if odometerTest == .requested || odometerTest == .reading { odometerTest = .idle }
        if source == .simulation {
            guard state == .simulation else { return }
            showSimulationPreview()
            stop()
            source = .obd
            simulatedFault = false
            simulatedWarnings = false
            if canConnectInBackground { scanForAdapters() }
        } else if canConnectInBackground && !retryScheduled {
            // Keep both a pending connection and an active trip across app switches.
            saveHistory()
            widget?.save(final: true)
        } else {
            stop()
        }
    }

    func forgetAdapter() {
        stop()
        widget?.clear()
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
        simulatedWarnings = false
        self.source = source
        activate()
    }

    func stop(_ reason: ConnectionIssue? = nil) {
        endTrip()
        adapter.disconnect(reason)
    }

    private func endTrip() {
        saveHistory()
        widget?.save(final: true)
        alertMonitor = AlertMonitor()
        identity = VehicleIdentity()
        savedVehicle = nil
        connectedProfile = nil
        estimate = RangeEstimate()
        widget?.resetTrip()
        task?.cancel()
        task = nil
        expiry?.cancel()
        expiry = nil
        advertised = []
        engineID = nil
        stoppedSince = nil
        state = .offline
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
        guard source == .simulation else { return }
        simulatedWarnings = enabled
        warningLights = Drive.warnings(enabled: enabled)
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

    private func configure(_ metrics: [Metric]) {
        supported = Set(metrics)
        readings = Dictionary(uniqueKeysWithValues: metrics.map { ($0, Reading()) })
        resetTrip()
    }

    // Previews use the same setup with a fixed sample instead of running a timer.
    func prepareSimulation() {
        guard source == .simulation else { return }
        stop()
        state = .simulation
        identity = Drive.identity
        configure(Drive.metrics)
        additional = Drive.additional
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
        warningLights = Drive.warnings(enabled: simulatedWarnings)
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
        vehiclePolling = engineID.flatMap {
            VehiclePolling(requests: vehicle.profile.requests(adapter.features), engineID: $0)
        }
        gear = nil
        warningLights = nil
        tires = nil
        tireScan = .idle
        odometerTest = .idle
        recorder.discovery?.resetConnection()
        serviceCounterMiles = nil
        serviceChecked = false
        simulatedOilChange = nil
        simulatedGenerated = false
        originalFuel = nil
        for metric in Metric.allCases where metric.isVehicleSpecific {
            supported.remove(metric)
            readings[metric] = nil
        }
    }

    var canReadTires: Bool {
        state == .live && vehiclePolling?.requests.tires != nil && readings[.speed]?.value == 0
            && (gear == nil || gear == .park)
    }

    func requestTires() {
        if canReadTires && tireScan != .reading { tireScan = .requested }
    }

    var canTestOdometer: Bool {
        source == .obd && state == .live && !inBackground
            && vehiclePolling?.requests.odometer != nil && readings[.speed]?.value == 0
            && (gear == .park || gear == nil) && odometerTest != .requested
            && odometerTest != .reading
    }

    func requestOdometerTest() {
        if canTestOdometer { odometerTest = .requested }
    }

    // Run inside the poll loop so only one operation owns the adapter, including
    // during the temporary protocol switch. Require new speed and selector replies.
    func testOdometer(_ reader: OBDReader, speed: Double?, guide: VehicleDiscovery? = nil)
        async throws
    {
        guard let polling = vehiclePolling, let read = polling.requests.odometer,
            !inBackground, speed == 0, let measured = readings[.speed]?.updatedAt
        else {
            odometerTest = .parkRequired
            return
        }
        odometerTest = .reading
        func active() -> Bool {
            polling === vehiclePolling && odometerTest == .reading && !inBackground
                && (guide == nil || (guide === recorder.discovery && guide?.waiting == true))
        }
        let selector = try await polling.readSelector(reader)
        try Task.checkCancellation()
        guard active() else {
            odometerTest = .idle
            return
        }
        record(.selector(selector))
        guard selector == .park, Date.now.timeIntervalSince(measured) < 3 else {
            odometerTest = .parkRequired
            return
        }
        let result = try await read(reader, active)
        try Task.checkCancellation()
        guard active(), let result else {
            odometerTest = .idle
            return
        }
        odometerTest = .finished(result)
    }

    func setTireOrder(_ order: [Int]?) {
        guard var sample = tires, source == .simulation || canReadTires else {
            return
        }
        sample.order = order
        guard order == nil || sample.wheels != nil else { return }
        tires = sample
        guard source == .obd else { return }
        savedVehicle?.tireOrder = order
        history.save()
    }

    // Only a fresh speed reply can start this path. Confirm Park before switching protocols.
    private func checkParkedScan(_ reader: OBDReader, speed: Double) async throws {
        guard let polling = vehiclePolling else { return }
        let manual = tireScan == .requested && !inBackground
        if tireScan == .requested { tireScan = .idle }
        guard polling.shouldCheckPark(speed: speed, manual: manual, gear: gear) else { return }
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
        var sample = try await polling.readTires(reader)
        try Task.checkCancellation()
        guard polling === vehiclePolling else { return 0 }
        tireScan = sample == nil ? .unavailable : .complete
        sample?.order = savedVehicle?.tireOrder ?? tires?.order
        guard let sample else {
            recorder.check(.tires, false, "No valid pressure readings")
            return 0
        }
        tires = sample
        supported.insert(.tirePressure)
        savedVehicle?.lastTires = sample
        history.save()
        let pressures = (sample.wheels ?? sample.sensors).compactMap(\.kPa)
        recorder.check(.tires, pressures.count >= 4, "\(pressures.count) sensors reporting")
        if recorder.active != nil { recorder.log(.decoded, "Tires", sample.summary(psi: false)) }
        evaluateTires()
        captureSnapshot()
        return pressures.count
    }

    func record(_ update: VehiclePolling.Update) {
        switch update {
        case .selector(let selector):
            recorder.check(.selector, selector != nil, selector?.name ?? "No valid reading")
            gear = selector
            if selector != nil { supported.insert(.gear) }
        case .fluid(let temperature):
            recorder.check(
                .fluid, temperature != nil, temperature == nil ? "No valid reading" : "Received")
            if let temperature { recorder.log(.decoded, "Transmission °C", String(temperature)) }
            if temperature != nil, supported.insert(.transmissionTemperature).inserted {
                readings[.transmissionTemperature] = Reading()
            }
            readings[.transmissionTemperature]?.record(temperature)
            if temperature != nil {
                evaluateMeasurement(.transmissionTemperature)
                captureSnapshot()
            }
        case .lights(let warnings):
            recorder.check(
                .lamps, warnings != nil, warnings == nil ? "No valid reading" : "Received")
            if let warnings {
                recorder.log(
                    .decoded, "Lights",
                    "ABS \(warnings.abs) brake \(warnings.brake) slip \(warnings.slip)")
            }
            warningLights = warnings
            for alarm in VehicleAlert.lamps {
                if let on = sensorState(alarm) { recordAlert(alarm, on ? 1 : 0) }
            }
            captureSnapshot()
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
        recordSettings()
        advertised = reader.supported
        engineID = reader.ecu
        resetVehicleReadings()
        configure(reader.parameters.map(\.metric))
        additional = reader.additionalParameters
        // Clear stale values even if the adapter is busy or a request stalls.
        expiry = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                let now = Date.now
                if vehiclePolling?.selectorExpired(at: now) == true { gear = nil }
                if vehiclePolling?.lightsExpired(at: now) == true { warningLights = nil }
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
                schedule.needsReadiness(inBackground: inBackground, alerts: alerts)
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
            if recorder.active != nil {
                recorder.reading(
                    parameter.metric, value: value, background: backgroundRead && inBackground,
                    usingAirFlow: usesAirFlow)
            }
            recordSensor(parameter.metric, value: value)
            if value != nil {
                misses = 0
                adapter.receivedSample(
                    engineOrVehicleMoving: engineOrVehicleMoving, stable: samples >= 12)
                if state != .live {
                    state = .live
                    widget?.clearPreview()
                    refreshDiagnostics()
                    evaluateService()
                }
                evaluateMeasurement(parameter.metric)
                captureSnapshot()
                if samples >= 12 { widget?.save() }
            } else {
                if parameter.metric == .voltage || parameter.metric == .rpm {
                    alertMonitor.interruptVoltage()
                }
                misses += 1
                if misses >= 6 { throw ConnectionIssue.noReply }
            }
            samples += 1
            if shouldEndBackgroundTrip() { throw ConnectionIssue.ignition }
            if parameter.metric == .speed, let guide = recorder.discovery, guide.waiting {
                try await captureDiscovery(guide, reader: reader, speed: value)
            } else if parameter.metric == .speed, odometerTest == .requested {
                try await testOdometer(reader, speed: value)
            } else if parameter.metric == .speed, let value {
                if value > 0, let guide = recorder.discovery {
                    if guide.driving { guide.moved = true }
                    if guide.phase != .baseline { guide.interrupt() }
                }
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
                    let update = try await polling.next(reader, background: alerts)
                {
                    try Task.checkCancellation()
                    if polling === vehiclePolling { record(update) }
                }
                try await Task.sleep(for: .milliseconds(500))
                continue
            }
            if value != nil, samples.isMultiple(of: 3), let polling = vehiclePolling,
                let update = try await polling.next(reader)
            {
                try Task.checkCancellation()
                if polling === vehiclePolling { record(update) }
            }
            // Interleave known extra readings with the usual instruments while parked.
            let discovering =
                recorder.discovery?.step == .engine && readings[.speed]?.value == 0
                && recorder.report.steps[DiscoveryStep.engine.rawValue] == nil
                && recorder.remainingExtras > 0
            if !inBackground, showingDiagnostics || discovering, !additional.isEmpty,
                samples.isMultiple(of: 3)
            {
                let index = extraIndex % additional.count
                let pid = additional[index].id
                let data = try await reader.current(pid)
                try Task.checkCancellation()
                if showingDiagnostics { additional[index].record(data) }
                if discovering {
                    let decoded = data.flatMap { AdditionalParameter(pid, bytes: $0)?.value }
                    recorder.extraReading(pid, decoded: decoded != nil)
                }
                extraIndex += 1
            }
        }
    }
}
