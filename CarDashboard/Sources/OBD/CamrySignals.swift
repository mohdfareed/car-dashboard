// Adapted from OBDb/Toyota-Camry by OBDb contributors, CC BY-SA 4.0.
// https://github.com/OBDb/Toyota-Camry/blob/ec3122d30aaaf34ec173dda20a03ff37bdb50b76/signalsets/v3/default.json
// This subset translates the 2125, 2128, 2182 and 213D signal definitions to Swift.
// Adapted signal definitions licensed under https://creativecommons.org/licenses/by-sa/4.0/
enum CamrySignals {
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
