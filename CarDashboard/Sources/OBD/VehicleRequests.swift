// An adapter opts into background restoration and commands beyond standard OBD-II.
nonisolated enum AdapterFeature {
    case backgroundConnection, stpx, stnKLine
}

/// Approved supplemental reads for a specific engine and adapter combination.
struct VehicleRequests {
    typealias Read<Value> = (OBDReader) async throws -> Value?

    let engineID: UInt16
    var selector: Read<GearSelector>?
    var fluid: Read<Double>?
    var lights: Read<WarningLights>?
    var tires: Read<TireSample>?

    func includes(_ metric: Metric) -> Bool {
        switch metric {
        case .gear: selector != nil
        case .transmissionTemperature: fluid != nil
        case .tirePressure: tires != nil
        default: false
        }
    }
}
