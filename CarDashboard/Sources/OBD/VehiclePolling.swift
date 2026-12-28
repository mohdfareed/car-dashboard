import Foundation

/// One schedule per verified profile and engine. The caller awaits each read in the
/// standard OBD loop so a multi-command exchange always has exclusive use of the bus.
final class VehiclePolling {
    enum Update {
        case selector(GearSelector?)
        case fluid(Double?)
        case lights(WarningLights?)
    }

    let requests: VehicleRequests
    private var nextSelector: Date
    private var nextFluid: Date
    private var nextLights: Date
    private var parked = ParkedScan()

    init?(requests: VehicleRequests?, engineID: UInt16) {
        guard let requests, requests.engineID == engineID else { return nil }
        self.requests = requests
        nextSelector = requests.selector == nil ? .distantFuture : .distantPast
        nextFluid = requests.fluid == nil ? .distantFuture : .distantPast
        nextLights = requests.lights == nil ? .distantFuture : .distantPast
    }

    func selectorExpired(at date: Date) -> Bool { date.timeIntervalSince(nextSelector) > 3 }
    func lightsExpired(at date: Date) -> Bool { date.timeIntervalSince(nextLights) > 10 }

    func shouldCheckPark(speed: Double, manual: Bool, gear: GearSelector?) -> Bool {
        guard requests.tires != nil, requests.selector != nil else { return false }
        let automatic = parked.checkSelector(speed: speed, at: .now)
        return speed == 0 && (manual || (automatic && (gear != nil || nextSelector <= .now)))
    }

    func readTires(_ reader: OBDReader) async throws -> TireSample? {
        parked.started()
        return try await requests.tires?(reader)
    }

    func readSelector(_ reader: OBDReader) async throws -> GearSelector? {
        let gear = try await requests.selector?(reader)
        nextSelector = Date.now.addingTimeInterval(gear == nil ? 10 : 0.75)
        return gear
    }

    func next(_ reader: OBDReader, background: AlertSettings? = nil) async throws -> Update? {
        let fluid =
            background.map {
                $0.notifications.contains(.transmission) && $0.transmissionCelsius != nil
            } ?? true
        let lights =
            background.map { !$0.notifications.isDisjoint(with: [.abs, .brake, .slip]) } ?? true
        let due = min(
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
        let value = try await requests.lights?(reader)
        nextLights = Date.now.addingTimeInterval(value == nil ? 60 : 5)
        return .lights(value)
    }
}
