import Foundation

// A tire scan can fail while the adapter and engine connection remain healthy.
enum TireScanIssue: String, Error {
    case setup = "The adapter couldn’t start a tire scan."
    case noResponse = "The tire pressure module didn’t respond."
    case noPressures = "The module responded without usable tire pressures."
}

typealias TireScanResult = Result<TireSample, TireScanIssue>

/// Slots are the ECU's numbered readings, never sensor serial numbers or inferred wheel positions.
struct TireSample: Codable, Equatable {
    struct Sensor: Codable, Equatable, Identifiable {
        let id: Int
        let kPa: Double?
        let celsius: Double?

        func pressure(_ unit: PressureUnit) -> String {
            guard let kPa else { return "—" }
            return unit.convert(kPa: kPa).formatted(
                .number.precision(.fractionLength(unit == .bar ? 2 : 0)))
        }

        func temperature(_ unit: TemperatureUnit) -> String? {
            guard let celsius else { return nil }
            let value = unit == .fahrenheit ? celsius * 1.8 + 32 : celsius
            return value.formatted(.number.precision(.fractionLength(0)))
                + (unit == .fahrenheit ? "°F" : "°C")
        }
    }

    static let corners = ["Front left", "Front right", "Rear left", "Rear right"]
    let date: Date
    let sensors: [Sensor]
    var order: [Int]?

    var wheels: [Sensor]? {
        guard let order, order.count == 4, Set(order).count == 4 else { return nil }
        let wheels = order.compactMap { slot in sensors.first { $0.id == slot } }
        return wheels.count == 4 ? wheels : nil
    }

    var pressures: [Double] { (wheels ?? sensors).compactMap(\.kPa) }

    func lowPressureMessage(below limit: Double, units: DisplayUnits) -> String {
        let mapped = wheels
        return (mapped ?? sensors).enumerated().compactMap { index, sensor -> String? in
            guard let pressure = sensor.kPa, pressure < limit else { return nil }
            let name = mapped == nil ? "Sensor \(sensor.id)" : Self.corners[index]
            return "\(name): \(Metric.tirePressure.format(pressure, units, includingUnit: true))"
        }.joined(separator: ", ")
    }

    func summary(_ unit: PressureUnit) -> String {
        let readings = wheels ?? sensors
        return readings.enumerated().map { index, sensor in
            let label = wheels == nil ? "Sensor \(sensor.id)" : Self.corners[index]
            let value =
                sensor.kPa == nil
                ? "Unavailable" : sensor.pressure(unit) + " " + unit.rawValue
            return "\(label) \(value)"
        }.joined(separator: ", ")
    }
}

/// The module can answer before the tire sensors have reported after ignition.
struct ParkedScan {
    private(set) var pending = true
    private var nextCheck = Date.distantPast
    private var isRetry = false

    mutating func checkSelector(speed: Double, at date: Date, running: Bool = false) -> Bool {
        if speed > 0 { self = ParkedScan() }
        guard speed == 0, pending, date >= nextCheck, !isRetry || running else { return false }
        nextCheck = date.addingTimeInterval(4)
        return true
    }

    mutating func started() { pending = false }

    mutating func incomplete(at date: Date) {
        guard !pending, !isRetry else { return }
        pending = true
        isRetry = true
        nextCheck = date.addingTimeInterval(60)
    }
}
