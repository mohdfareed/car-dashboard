// An adapter opts into background restoration and commands beyond standard OBD-II.
nonisolated enum AdapterFeature {
    case backgroundConnection, stpx, stnKLine, stnMonitor
}

/// Unverified readings for one developer test. Never merged with trip or vehicle history.
struct OdometerReadings: Equatable {
    enum Result: Equatable {
        case notAdvertised, unavailable, unrecognized
        case kilometers(Double)
        case miles(Int)
        case unknownUnit(Int)
    }

    let standard: Result
    let manufacturer: Result
    let broadcast: Result
}

/// Stationary comparisons only. Their contents are not instrument readings.
nonisolated enum ComparisonSignal: String, CaseIterable {
    case doors, headlights, hazards, climate
}

/// Approved supplemental reads for a specific engine and adapter combination.
struct VehicleRequests {
    typealias Read<Value> = (OBDReader) async throws -> Value?

    let engineID: UInt16
    var selector: Read<GearSelector>?
    var fluid: Read<Double>?
    var lights: Read<WarningLights>?
    var tires: Read<TireSample>?
    var serviceMiles: ((OBDReader, () -> Bool) async throws -> Int?)?
    var comparison: ((OBDReader, ComparisonSignal, () -> Bool) async throws -> [UInt8]?)?
    var odometer: ((OBDReader, () -> Bool) async throws -> OdometerReadings?)?

    func includes(_ metric: Metric) -> Bool {
        switch metric {
        case .gear: selector != nil
        case .transmissionTemperature: fluid != nil
        case .tirePressure: tires != nil
        default: false
        }
    }
}
