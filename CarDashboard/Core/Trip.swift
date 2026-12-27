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

    static func cost(liters: Double?, pricePerLiter: Double?) -> Double? {
        guard let liters, liters >= 0, let pricePerLiter, pricePerLiter > 0 else { return nil }
        let cost = liters * pricePerLiter
        return cost.isFinite ? cost : nil
    }

    // Approximate gasoline flow in L/h from g/s at stoichiometry and 745 g/L.
    static func gasolineRate(airFlow: Double?) -> Double? {
        guard let airFlow, airFlow.isFinite, airFlow >= 0 else { return nil }
        return airFlow * 3600 / (14.7 * 745)
    }

    @discardableResult
    mutating func sample(speed: Double?, rate: Double?, at time: Date)
        -> (km: Double, liters: Double)?
    {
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
        return (km, liters)
    }
}

/// The driving average outlives a trip. The tank reading belongs only to this connection.
struct RangeEstimate {
    enum Basis: String {
        case rated = "EPA estimate"
        case learning = "EPA rating and your driving"
        case driving = "Driving average"
    }

    var basis: Basis {
        guard distance > 0, fuel > 0 else { return .rated }
        return fuel < 1 ? .learning : .driving
    }

    private(set) var distance: Double
    private(set) var fuel: Double
    private var tank: (liters: Double, date: Date)?

    init(distance: Double = 0, fuel: Double = 0) {
        self.distance = distance
        self.fuel = fuel
    }

    mutating func learn(_ interval: (km: Double, liters: Double)?) {
        guard let interval else { return }
        distance += interval.km
        fuel += interval.liters
    }

    func kilometers(remaining: Double?, vehicle: Vehicle) -> Double? {
        guard let remaining, let rating = vehicle.ratedKmPerLiter else { return nil }
        // One liter at the combined rating anchors the first estimate. After 9 L of
        // measured driving, real data carries 90% of the weight. Never save this prior.
        let efficiency = distance > 0 && fuel > 0 ? (distance + rating) / (fuel + 1) : rating
        return remaining * efficiency
    }

    // Follow fuel consumption between tank readings. Blend small gauge steps over
    // 30 seconds, but accept a refill, a large drop or a low tank immediately.
    mutating func updateTank(
        remaining: Double?, capacity: Double?, measuredAt: Date?, consumed: Double
    ) -> Double? {
        guard let remaining, let capacity, let measuredAt else {
            tank = nil
            return nil
        }
        var liters = remaining
        if let tank {
            let expected = max(0, tank.liters - consumed)
            let elapsed = measuredAt.timeIntervalSince(tank.date)
            if (0...30).contains(elapsed), abs(remaining - expected) < capacity * 0.10,
                remaining > capacity * 0.05 || remaining >= expected
            {
                liters = expected + (remaining - expected) * (1 - exp(-elapsed / 30))
            }
        }
        tank = (liters, measuredAt)
        return liters
    }
}

extension VehicleSession {
    func calculationDescription(_ metric: Metric) -> String {
        let method =
            usesAirFlow
            ? "Fuel use is estimated from mass airflow. Fuel blends, cold starts and coasting can affect accuracy."
            : "Fuel use comes from the engine’s reported fuel rate."
        switch metric {
        case .fuelRemaining:
            return
                "Reported fuel level multiplied by the selected vehicle’s tank capacity. Some fuel may be unusable."
        case .fillCost:
            return
                "Estimated cost to fill the tank, based on the reported fuel level, tank capacity and fuel price in Settings. The amount you pay at the pump may vary."
        case .estimatedRange:
            let learning =
                supported.contains(.economy)
                ? "The more fuel you use while connected, the more your driving counts. \(method)"
                : "This car isn’t reporting enough data to learn from this drive."
            return
                "Range uses the fuel left in the tank. It starts with the EPA combined rating and learns from this car’s driving history. \(learning) No reserve is deducted."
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
