import Foundation

/// Slots are the ECU's numbered readings, never sensor serial numbers or inferred wheel positions.
struct TireSample: Codable, Equatable {
    struct Sensor: Codable, Equatable, Identifiable {
        let id: Int
        let kPa: Double?
        let celsius: Double?

        func pressure(psi: Bool) -> String {
            guard let kPa else { return "—" }
            return (psi ? kPa / 6.894757 : kPa).formatted(.number.precision(.fractionLength(0)))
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

    func summary(psi: Bool) -> String {
        let readings = wheels ?? sensors
        return readings.enumerated().map { index, sensor in
            let label = wheels == nil ? "Sensor \(sensor.id)" : Self.corners[index]
            let value =
                sensor.kPa == nil
                ? "Unavailable" : sensor.pressure(psi: psi) + (psi ? " psi" : " kPa")
            return "\(label) \(value)"
        }.joined(separator: ", ")
    }
}
