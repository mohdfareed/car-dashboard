import Foundation

/// Integrate only observed intervals. Economy pairs distance and fuel from the same samples.
struct Trip {
    private var previous: (time: Date, speed: Double?, rate: Double?)?
    private var pairedDistance = 0.0
    private var pairedFuel = 0.0
    private(set) var distance = 0.0
    private(set) var fuel = 0.0

    var economy: Double? {
        guard pairedDistance >= 0.1, pairedFuel >= 0.005 else { return nil }
        return 100 * pairedFuel / pairedDistance
    }

    static func remaining(level: Double?, capacity: Double?) -> Double? {
        guard let level, (0...100).contains(level), let capacity, capacity > 0 else { return nil }
        return capacity * level / 100
    }

    // Approximate gasoline flow in L/h from g/s at stoichiometry and 745 g/L.
    static func gasolineRate(airFlow: Double?) -> Double? {
        guard let airFlow, airFlow.isFinite, airFlow >= 0 else { return nil }
        return airFlow * 3600 / (14.7 * 745)
    }

    @discardableResult
    mutating func sample(
        speed: Double?, rate: Double?, level: Double?, capacity: Double?, at time: Date
    ) -> Double? {
        let speed = speed.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let rate = rate.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        defer { previous = (time, speed, rate) }
        guard let previous else { return nil }
        let elapsed = time.timeIntervalSince(previous.time)
        guard elapsed > 0, elapsed <= 4 else { return nil }
        func integral(_ a: Double?, _ b: Double?) -> Double? {
            guard let a, let b else { return nil }
            return (a + b) * elapsed / 7200
        }
        let km = integral(previous.speed, speed)
        let liters = integral(previous.rate, rate)
        distance += km ?? 0
        fuel += liters ?? 0
        guard let km, let liters else { return nil }
        pairedDistance += km
        pairedFuel += liters
        guard let economy, let remaining = Self.remaining(level: level, capacity: capacity) else {
            return nil
        }
        return 100 * remaining / economy
    }
}

extension VehicleSession {
    func calculationCaption(_ metric: Metric) -> String {
        if metric == .tripDistance { return "This trip" }
        if metric == .fuelRemaining { return "From tank level" }
        return usesAirFlow ? "Airflow estimate" : "This trip"
    }

    func calculationDescription(_ metric: Metric) -> String {
        let method =
            usesAirFlow
            ? "Fuel use is estimated from mass airflow. Fuel blends, cold starts and coasting can affect accuracy."
            : "Fuel use comes from the engine’s reported fuel rate."
        switch metric {
        case .fuelRemaining:
            return
                "Reported fuel level multiplied by the selected vehicle’s tank capacity. Some fuel may be unusable."
        case .estimatedRange:
            return
                "Remaining fuel divided by average consumption on this trip. No reserve is deducted. \(method)"
        case .tripDistance:
            return "Distance from vehicle speed while connected. Gaps in readings are skipped."
        case .tripFuel:
            return "Fuel used while connected, including time spent idling. \(method)"
        case .tripCost:
            return "Trip fuel multiplied by the fuel price in Settings. \(method)"
        case .economy:
            return
                "Average fuel economy while speed and fuel use are both available. Compare similar drives. \(method)"
        default: return ""
        }
    }
}
