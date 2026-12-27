import Foundation

extension OBD {
    struct Parameter {
        let pid: UInt8
        let metric: Metric
        let decode: ([UInt8]) -> Double?

        init(
            _ pid: UInt8, _ metric: Metric, length: Int = 1,
            _ transform: @escaping (Double) -> Double = { $0 }
        ) {
            self.pid = pid
            self.metric = metric
            decode = { bytes in
                guard bytes.count >= length else { return nil }
                let value =
                    length == 1 ? Double(bytes[0]) : Double(bytes[0]) * 256 + Double(bytes[1])
                return transform(value)
            }
        }
    }

    static let parameters: [Parameter] = {
        func percent(_ a: Double) -> Double { a * 100 / 255 }
        func temperature(_ a: Double) -> Double { a - 40 }
        func trim(_ a: Double) -> Double { (a - 128) * 100 / 128 }
        func lambda(_ ab: Double) -> Double { ab / 32768 }
        return [
            Parameter(0x04, .load, percent),
            Parameter(0x05, .coolant, temperature),
            Parameter(0x06, .shortTrim1, trim),
            Parameter(0x07, .longTrim1, trim),
            Parameter(0x08, .shortTrim2, trim),
            Parameter(0x09, .longTrim2, trim),
            Parameter(0x0A, .fuelPressure) { $0 * 3 },
            Parameter(0x0B, .manifold),
            Parameter(0x0C, .rpm, length: 2) { $0 / 4 },
            Parameter(0x0D, .speed),
            Parameter(0x0E, .timing) { $0 / 2 - 64 },
            Parameter(0x0F, .intake, temperature),
            Parameter(0x10, .airFlow, length: 2) { $0 / 100 },
            Parameter(0x11, .throttle, percent),
            Parameter(0x15, .oxygen1) { $0 / 200 },
            Parameter(0x19, .oxygen2) { $0 / 200 },
            Parameter(0x1F, .runTime, length: 2),
            Parameter(0x21, .milDistance, length: 2),
            Parameter(0x2E, .purge, percent),
            Parameter(0x2F, .fuel, percent),
            Parameter(0x30, .warmups),
            Parameter(0x31, .sinceClear, length: 2),
            Parameter(0x32, .vaporPressure, length: 2) { ($0 >= 32768 ? $0 - 65536 : $0) / 4 },
            Parameter(0x33, .barometric),
            Parameter(0x34, .lambda1, length: 4, lambda),
            Parameter(0x38, .lambda2, length: 4, lambda),
            Parameter(0x3C, .catalyst1, length: 2) { $0 / 10 - 40 },
            Parameter(0x3D, .catalyst2, length: 2) { $0 / 10 - 40 },
            Parameter(0x42, .voltage, length: 2) { $0 / 1000 },
            Parameter(0x43, .absoluteLoad, length: 2, percent),
            Parameter(0x44, .commandedRatio, length: 2, lambda),
            Parameter(0x45, .relativeThrottle, percent),
            Parameter(0x46, .ambient, temperature),
            Parameter(0x49, .pedal, percent),
            Parameter(0x4D, .milTime, length: 2),
            Parameter(0x4E, .sinceClearTime, length: 2),
            Parameter(0x5C, .oil, temperature),
            Parameter(0x5E, .fuelRate, length: 2) { $0 / 20 },
        ]
    }()
}
