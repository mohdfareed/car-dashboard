// Adapted from OBDb/Toyota-Camry by OBDb contributors, CC BY-SA 4.0.
// https://github.com/OBDb/Toyota-Camry/blob/ec3122d30aaaf34ec173dda20a03ff37bdb50b76/signalsets/v3/default.json
// Additional 2141 definition from https://github.com/OBDb/Toyota-Camry/blob/51ba9b0e9e649944152f39ed8fc03c000c22598c/signalsets/v3/default.json
// Adapted signal definitions licensed under https://creativecommons.org/licenses/by-sa/4.0/
enum CamrySignals {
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

    static func warnings(_ bytes: [UInt8]) -> WarningLights? {
        guard let flags = bytes.first, flags != 0xFF else { return nil }
        return WarningLights(
            abs: flags & 0x80 != 0, brake: flags & 0x40 != 0, slip: flags & 0x20 != 0)
    }
}
