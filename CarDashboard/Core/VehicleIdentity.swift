import Foundation

struct VehicleIdentity {
    var vin: VIN?
    var computer: String?
    var calibrations: [String] = []
    var verificationNumbers: [String] = []
}

/// Only a complete, checksum-valid US VIN can link a connection to saved data.
struct VIN: Equatable {
    let value: String

    init?(_ value: String) {
        // 49 CFR 565.15. The ninth position is the check digit, including X for 10.
        let bytes = Array(value.utf8)
        guard bytes.count == 17, Set(bytes).count > 1 else { return nil }
        let weights = [8, 7, 6, 5, 4, 3, 2, 10, 0, 9, 8, 7, 6, 5, 4, 3, 2]
        var sum = 0
        for (byte, weight) in zip(bytes, weights) {
            let number: Int
            switch byte {
            case 48...57: number = Int(byte - 48)  // 0–9
            case 65...72: number = Int(byte - 64)  // A–H
            case 74...78, 80, 82: number = Int(byte - 73)  // J–N, P, R
            case 83...90: number = Int(byte - 81)  // S–Z
            default: return nil
            }
            sum += number * weight
        }
        let remainder = sum % 11
        guard bytes[8] == (remainder == 10 ? 88 : 48 + UInt8(remainder)) else { return nil }
        self.value = value
    }

    var vehicle: Vehicle? {
        // Toyota 2GR-FE sedan, model year A (2010), Georgetown or Tsutsumi.
        let model = value.prefix(8)
        let yearAndPlant = value.dropFirst(9).prefix(2)
        guard value.suffix(6).allSatisfy(\.isNumber) else { return nil }
        switch (model, yearAndPlant) {
        case ("4T1BK3EK", "AU"), ("JTNBK3EK", "A3"): return .camry
        default: return nil
        }
    }
}
