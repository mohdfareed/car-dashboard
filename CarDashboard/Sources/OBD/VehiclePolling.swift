import Foundation

/// One schedule per verified profile and engine. The caller awaits each read in the
/// standard OBD loop so a multi-command exchange always has exclusive use of the bus.
final class VehiclePolling {
    enum Update {
        case selector(GearSelector?)
        case fluid(Double?)
        case lights(WarningLights?)
        case fuelLevel(Double?)
    }

    let requests: VehicleRequests
    private var nextSelector: Date
    private var nextFluid: Date
    private var nextLights: Date
    private var nextFuel = Date.distantPast
    private var parked = ParkedScan()

    init?(requests: VehicleRequests?, engineID: UInt16, limited: Bool = false) {
        guard var requests, requests.engineID == engineID else { return nil }
        if limited {
            // These two reads use the engine's existing diagnostic filter.
            requests = VehicleRequests(
                engineID: engineID, selector: requests.selector, fluid: requests.fluid)
        }
        self.requests = requests
        nextSelector = requests.selector == nil ? .distantFuture : .distantPast
        nextFluid = requests.fluid == nil ? .distantFuture : .distantPast
        nextLights = requests.lights == nil ? .distantFuture : .distantPast
    }

    func selectorExpired(at date: Date) -> Bool { date.timeIntervalSince(nextSelector) > 3 }
    func lightsExpired(at date: Date) -> Bool { date.timeIntervalSince(nextLights) > 10 }

    func shouldCheckPark(speed: Double, manual: Bool, gear: GearSelector?, rpm: Reading?) -> Bool {
        guard requests.tires != nil, requests.selector != nil else { return false }
        let now = Date.now
        let running =
            (rpm?.value ?? 0) > 500 && now.timeIntervalSince(rpm?.updatedAt ?? .distantPast) < 4
        let automatic = parked.checkSelector(speed: speed, at: now, running: running)
        return speed == 0 && (manual || (automatic && (gear != nil || nextSelector <= .now)))
    }

    func retryIncompleteScan() { parked.incomplete(at: .now) }

    func readTires(_ reader: OBDReader) async throws -> TireScanResult {
        parked.started()
        return try await requests.tires?(reader) ?? .failure(.setup)
    }

    func readSelector(_ reader: OBDReader) async throws -> GearSelector? {
        let gear = try await requests.selector?(reader)
        nextSelector = Date.now.addingTimeInterval(gear == nil ? 10 : 0.75)
        return gear
    }

    func next(_ reader: OBDReader, background: AlertSettings? = nil, includeFuel: Bool = false)
        async throws -> Update?
    {
        let fluid =
            background.map {
                $0.notifications.contains(.transmission) && $0.transmissionCelsius != nil
            } ?? true
        let lights =
            background.map { !$0.notifications.isDisjoint(with: requests.lampSignals) } ?? true
        let fuel = includeFuel && requests.fuelLevel != nil
        let due = min(
            fuel ? nextFuel : .distantFuture,
            background == nil ? nextSelector : .distantFuture, fluid ? nextFluid : .distantFuture,
            lights ? nextLights : .distantFuture)
        guard due <= .now else { return nil }
        if background == nil, due == nextSelector {
            return .selector(try await readSelector(reader))
        }
        if fluid, due == nextFluid {
            let value = try await requests.fluid?(reader)
            nextFluid = Date.now.addingTimeInterval(value == nil ? 60 : 8)
            return .fluid(value)
        }
        if fuel, due == nextFuel {
            let input = try await requests.fuelLevel?(reader)
            nextFuel = Date.now.addingTimeInterval(input == nil ? 60 : 15)
            return .fuelLevel(input)
        }
        let value = try await requests.lights?(reader)
        nextLights = Date.now.addingTimeInterval(value == nil ? 60 : 5)
        return .lights(value)
    }
}
