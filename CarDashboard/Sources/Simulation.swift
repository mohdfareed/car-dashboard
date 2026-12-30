import Foundation

enum Drive: String, CaseIterable, Codable {
    case city = "City"
    case highway = "Highway"
    case idle = "Idle"

    static let vehicle = Vehicle.sample
    static let metrics = Metric.sensors
    static let capabilities = VehicleCapabilities(
        metrics: Set(metrics), sensorAlarms: Set(VehicleAlert.sensors))

    static let identity = VehicleIdentity(
        computer: "Engine control module", calibrations: ["SAMPLE-01"],
        verificationNumbers: ["1234ABCD"])

    static let additional = [
        ExtraReading(id: "fuelSystem", name: "Fuel system status", value: "Closed loop"),
        ExtraReading(
            id: "oxygen", name: "Oxygen sensor locations", value: "B1S1, B1S2, B2S1, B2S2"),
        ExtraReading(id: "emissions", name: "Emissions standard", value: "OBD-II"),
        ExtraReading(id: "fuel", name: "Fuel type", value: "Gasoline"),
    ]

    static func tires(at date: Date, low: Bool = false) -> TireSample {
        let sensors = [low ? 162.0 : 228.0, 234, 221, 227].enumerated().map { index, pressure in
            TireSample.Sensor(id: index + 1, kPa: pressure, celsius: 31 - Double(index))
        }
        return TireSample(date: date, sensors: sensors, order: [1, 2, 3, 4])
    }

    static func warnings(enabled: Bool) -> WarningLights {
        // Check engine comes from the sample trouble-code scan.
        let example: Set<VehicleAlert> = [.abs, .slip, .airbag]
        return Dictionary(
            uniqueKeysWithValues: VehicleAlert.sensors.filter { $0 != .engine }.map {
                ($0, enabled && example.contains($0))
            })
    }

    func readings(seconds t: Double) -> [Metric: Double] {
        let speed: Double
        let rpm: Double
        let load: Double
        switch self {
        case .city:
            let cycle = t * 2 * .pi / 64
            speed = max(0, 32 + 36 * cos(cycle) + 6 * sin(3 * cycle))
            rpm = 715 + speed * 21 + 540 * max(0, -sin(cycle)) + 24 * sin(2 * t)
            load = 19 + 0.3 * speed + 29 * max(0, -sin(cycle))
        case .highway:
            speed = 106 + 5 * sin(t / 6) + 3 * cos(t / 3)
            rpm = speed * 18.6 + 35 * sin(t)
            load = 43 + 12 * sin(t / 3)
        case .idle:
            speed = 0
            rpm = 705 + 17 * sin(t * 1.8)
            load = 18 + 2 * sin(t / 4)
        }
        let wave = sin(t * 2)
        let airflow = rpm * load / 4200
        return [
            .speed: speed, .rpm: rpm, .load: load,
            .coolant: 89 + 2 * sin(t / 18), .oil: 94 + 3 * sin(t / 26), .ambient: 24,
            .voltage: 13.9 + 0.14 * sin(t / 3), .runTime: 1320 + t, .intake: 36 - speed / 14,
            .airFlow: airflow, .manifold: 18 + load * 0.86, .barometric: 101,
            .throttle: 10 + 0.42 * load, .relativeThrottle: 0.42 * load,
            .pedal: max(0, (load - 20) * 0.88),
            .timing: 6 + 0.28 * load, .fuelPressure: 312 + 3 * wave, .shortTrim1: 2 * wave,
            .shortTrim2: 1 + 2 * sin(t * 1.3), .longTrim1: -1.6, .longTrim2: 0.8,
            .purge: speed == 0 ? 0 : 24 + 5 * sin(t / 4), .vaporPressure: -230 + 16 * wave,
            .fuelRate: airflow * 0.33, .oxygen1: 0.63 + 0.04 * wave,
            .oxygen2: 0.67 + 0.025 * sin(t),
            .lambda1: 1 + 0.01 * wave, .lambda2: 1 + 0.015 * cos(t), .catalyst1: 404 + 2 * load,
            .catalyst2: 398 + 2 * load, .absoluteLoad: load * 0.84, .commandedRatio: 1,
            .warmups: 126, .sinceClear: 2540, .milDistance: 0, .milTime: 0, .sinceClearTime: 3980,
        ]
    }

    static func diagnostics(fault: Bool) -> Diagnostics {
        Diagnostics(
            freezeFrame: fault
                ? FreezeFrame(
                    code: "P0455", values: [.speed: 44, .rpm: 1380, .coolant: 88, .load: 29]) : nil,
            requestedFrame: fault,
            readiness: Readiness(
                checkEngine: fault, storedCount: fault ? 1 : 0,
                monitors: [
                    "Catalyst": true, "Oxygen sensor": true, "Misfire": true,
                    "Evaporative system": !fault, "Fuel system": true, "Components": true,
                ]),
            codes: [.stored: fault ? ["P0455"] : [], .pending: [], .permanent: []],
            scannedAt: .now)
    }
}
