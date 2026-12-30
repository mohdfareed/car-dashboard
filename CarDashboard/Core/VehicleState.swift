import Foundation

/// Last good samples only. Trip integration, notification state, identifiers and raw
/// replies never come from this record. Tire scans have their own timestamp and mapping.
struct VehicleState: Codable {
    var date: Date
    var capabilities: VehicleCapabilities
    var samples: [Metric: Sample]
    var diagnostics: Diagnostics
    var gear: GearSelector?
    var lights: WarningLights?
    var alarms: Set<VehicleAlert>
    var additional: [ExtraReading]
    var serviceCounterMiles: Int?

    // Older versions saved just the Home Screen summary. Recover its numeric fields
    // only when the widget belongs to this exact car.
    init(summary: VehicleSnapshot) {
        date = summary.date
        samples = [:]
        for (metric, value) in [
            Metric.fuel: summary.fuelPercent, .estimatedRange: summary.trip?.rangeKilometers,
            .tripDistance: summary.trip?.distanceKilometers, .tripFuel: summary.trip?.litersUsed,
        ] {
            if let value { samples[metric] = Sample(date: summary.date, value: value) }
        }
        capabilities = VehicleCapabilities(metrics: Set(samples.keys))
        diagnostics = Diagnostics()
        alarms = Set(VehicleAlert.allCases.filter { summary.signs.contains($0.sign) })
        additional = []
    }

    init(session: VehicleSession) {
        let samples = session.readings.compactMapValues(\.lastSample)
        self.samples = samples
        date = samples.filter { !$0.key.isCalculated }.values.map(\.date).max() ?? .now
        capabilities = session.capabilities
        diagnostics = session.diagnostics
        serviceCounterMiles = session.serviceCounterMiles
        gear = session.lastGear
        lights = session.lastLights
        alarms = Set(session.activeAlarms)
        additional = session.additional.map { item in
            var reading = item
            reading.value = reading.value ?? session.lastExtra[reading.id]
            return reading
        }
        if let previous = session.savedVehicle?.lastState {
            retainMissingReadings(from: previous, hasTires: session.tires != nil)
        }
    }

    // A brief reconnect can finish before the slower sensors have replied. Carry
    // those samples forward with their original dates, only for offline display.
    private mutating func retainMissingReadings(from previous: Self, hasTires: Bool) {
        var missing = capabilities.metrics.subtracting(samples.keys)
        if hasTires { missing.remove(.tirePressure) }
        for (metric, sample) in previous.samples
        where missing.contains(metric) || (metric.usesFuelLevel && missing.contains(.fuel)) {
            samples[metric] = sample
        }
        if capabilities.metrics.contains(.gear), gear == nil { gear = previous.gear }
        if capabilities.serviceCounter && serviceCounterMiles == nil {
            serviceCounterMiles = previous.serviceCounterMiles
        }
        if diagnostics.scannedAt == nil {
            let current = diagnostics.readiness
            diagnostics = previous.diagnostics
            if let current { diagnostics.readiness = current }
        }
        if let previousLights = previous.lights {
            let retained = previousLights.filter { capabilities.sensorAlarms.contains($0.key) }
            if !retained.isEmpty {
                lights = retained.merging(lights ?? [:]) { _, current in current }
            }
        }
        for alarm in previous.alarms {
            if let metric = alarm.metric, missing.contains(metric) { alarms.insert(alarm) }
        }
        for index in additional.indices where additional[index].value == nil {
            let id = additional[index].id
            additional[index].value = previous.additional.first { $0.id == id }?.value
        }
    }
}
