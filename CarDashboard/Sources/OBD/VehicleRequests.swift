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

/// Candidate switch bits in a parked check. They cannot enter the live lamp feed.
struct IndicatorProbe {
    let byteCount: Int
    var oilPressure: Bool?
    var checkEngine: Bool?
    var passengerBuckle: Bool?
    var driverBuckle: Bool?
    var doorOpen: Bool?
}

/// Approved supplemental reads for a specific engine and adapter combination.
struct VehicleRequests {
    typealias Read<Value> = (OBDReader) async throws -> Value?

    let engineID: UInt16
    var selector: Read<GearSelector>?
    var fluid: Read<Double>?
    var lights: Read<WarningLights>?
    var lampSignals: Set<VehicleAlert> = []
    var tires: ((OBDReader) async throws -> TireScanResult)?
    typealias Probe = (OBDReader, () -> Bool) async throws -> IndicatorProbe?
    var clusterSwitches: Probe?
    var bodySwitches: Probe?
    var serviceMiles: ((OBDReader, () -> Bool) async throws -> Int?)?
    var fuelLevel: Read<Double>?
    var oilCandidate: Read<Double>?
    var comparison: ((OBDReader, ComparisonSignal, () -> Bool) async throws -> [UInt8]?)?
    var odometer: ((OBDReader, () -> Bool) async throws -> OdometerReadings?)?

    var metrics: Set<Metric> {
        var result: Set<Metric> = []
        if selector != nil { result.insert(.gear) }
        if fluid != nil { result.insert(.transmissionTemperature) }
        if tires != nil { result.insert(.tirePressure) }
        if fuelLevel != nil { result.insert(.fuel) }
        return result
    }
}

extension Vehicle {
    func obdRequests(for features: Set<AdapterFeature>) -> VehicleRequests? {
        switch self {
        case .camry: .camry(features: features)
        case .generic, .sample: nil
        }
    }
}
