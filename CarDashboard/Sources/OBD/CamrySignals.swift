// Adapted from OBDb/Toyota-Camry by OBDb contributors, CC BY-SA 4.0.
// https://github.com/OBDb/Toyota-Camry/blob/ec3122d30aaaf34ec173dda20a03ff37bdb50b76/signalsets/v3/default.json
// Additional 2141 definition from https://github.com/OBDb/Toyota-Camry/blob/51ba9b0e9e649944152f39ed8fc03c000c22598c/signalsets/v3/default.json
// Adapted signal definitions licensed under https://creativecommons.org/licenses/by-sa/4.0/
enum CamrySignals {
    // Instrument cluster 2129 reports half-liter steps. Reject a missing sender
    // or a reading beyond the tank instead of clamping it to empty or full.
    static func fuelPercent(_ input: UInt8, tankLiters: Double?) -> Double? {
        guard let tankLiters, tankLiters > 0, input != 0xFF else { return nil }
        let liters = Double(input) * 0.5
        guard liters <= tankLiters else { return nil }
        return 100 * liters / tankLiters
    }

    // OBDb 7C0.7C8.2141. A 2009 sample reports 100 miles per step.
    // This is a reset counter candidate, never absolute mileage or oil quality.
    static func serviceMiles(_ bytes: [UInt8]) -> Int? {
        guard bytes.count == 1, let value = bytes.first, value != 0xFF else { return nil }
        return Int(value) * 100
    }

    static func odometer(_ bytes: [UInt8]) -> OdometerReadings.Result {
        guard bytes.count == 3 else { return .unrecognized }
        let kilometers = bytes.reduce(0) { ($0 << 8) | Int($1) }
        guard kilometers != 0xFF_FFFF else { return .unrecognized }
        return .kilometers(Double(kilometers))
    }

    static func selector(_ bytes: [UInt8]) -> GearSelector? {
        guard bytes.count >= 4 else { return nil }
        // Only one of Toyota's P, R, N and D switches may be active.
        switch bytes[3] & 0xF0 {
        case 0x80: return .park
        case 0x40: return .reverse
        case 0x20: return .neutral
        case 0x10: return .drive
        default: return nil
        }
    }

    static func fluidTemperature(_ bytes: [UInt8]) -> Double? {
        guard bytes.count >= 2 else { return nil }
        let raw = Int(bytes[0]) * 256 + Int(bytes[1])
        guard raw != 0xFFFF else { return nil }
        return Double(raw) / 256 - 40
    }

    // 7B0.7B8.213D. The V6's skid control buzzer is distinct from a master warning.
    // The ECB lamp in other variants isn't listed for this brake controller.
    private static let masks: [VehicleAlert: UInt8] = [
        .abs: 0x80, .brake: 0x40, .slip: 0x20, .skidBuzzer: 0x10,
    ]
    static let lamps = Set(masks.keys)

    static func warnings(_ bytes: [UInt8]) -> WarningLights? {
        guard let flags = bytes.first, flags != 0xFF else { return nil }
        return masks.mapValues { flags & $0 != 0 }
    }

    // OBDb 7C0.7C8.2112. Some meters return only one byte, with none of these switches.
    static func clusterSwitches(_ bytes: [UInt8]) -> IndicatorProbe? {
        guard !bytes.isEmpty, !bytes.allSatisfy({ $0 == 0xFF }) else { return nil }
        var probe = IndicatorProbe(byteCount: bytes.count)
        if bytes.indices.contains(1), bytes[1] != 0xFF {
            probe.passengerBuckle = bytes[1] & 0x80 != 0
            probe.checkEngine = bytes[1] & 0x01 != 0
        }
        if bytes.indices.contains(4), bytes[4] != 0xFF {
            probe.oilPressure = bytes[4] & 0x10 != 0
        }
        return probe
    }

    // Later Toyota 0x620 layout from opendbc. Compare only, never infer a warning
    // from a buckle switch or assume a particular seat is occupied.
    static func bodySwitches(_ bytes: [UInt8]) -> IndicatorProbe? {
        guard bytes.count == 8, bytes[5] != 0xFF || bytes[7] != 0xFF else { return nil }
        return IndicatorProbe(
            byteCount: bytes.count,
            driverBuckle: bytes[7] == 0xFF ? nil : bytes[7] & 0x40 != 0,
            doorOpen: bytes[5] == 0xFF ? nil : bytes[5] & 0x3C != 0)
    }
}
