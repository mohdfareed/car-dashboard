import Foundation

// These raw values are stored in preferences and in each saved vehicle.
enum Vehicle: String, CaseIterable, Codable {
    case generic, camry, sample

    static let profiles = allCases.filter { $0 != .sample }

    var profile: VehicleProfile {
        switch self {
        case .generic: .generic
        case .camry: .camry
        case .sample: .sample
        }
    }

    var name: String { profile.name }
    var details: String { profile.details }
    var tankLiters: Double? { profile.tankLiters }
    var ratedKmPerLiter: Double? { profile.ratedKmPerLiter }
}

struct VehicleProfile {
    struct Wheel: Identifiable {
        let inches: Int
        let tireSize: String
        let coldPSI: Int
        let coldKPa: Double

        var id: Int { inches }
    }

    let name: String
    let details: String
    let pickerTitle: String
    var tankLiters: Double?
    var ratedKmPerLiter: Double?
    var lowFuelPercent: Int?
    var highCoolantCelsius: Int?
    var tachometerRedZone: Int?
    var chargingRange: ClosedRange<Double>?
    var oilReminderMiles: (soon: Int, due: Int)?
    var wheels: [Wheel] = []
    var estimatesFuelFromAirFlow = false
    var matches: (VIN) -> Bool = { _ in false }

    static let generic = Self(
        name: "My Car", details: "Standard readings", pickerTitle: "Generic")

    static let sample = Self(
        name: "Demo Car", details: "Simulated readings", pickerTitle: "Demo Car",
        tankLiters: 70, ratedKmPerLiter: 10, lowFuelPercent: 15,
        highCoolantCelsius: 105, tachometerRedZone: 6300, chargingRange: 12...15.5,
        oilReminderMiles: (4500, 5000),
        wheels: [.init(inches: 16, tireSize: "P215/60R16", coldPSI: 30, coldKPa: 210)])

    static let camry = Self(
        name: "Toyota Camry", details: "2010 · 3.5L V6 · US",
        pickerTitle: "2010 Toyota Camry V6 (US)",
        tankLiters: 70,
        // EPA combined rating of 23 US mpg, converted to km per liter.
        ratedKmPerLiter: 23 * 1.609344 / 3.785411784,
        // Toyota's low fuel light comes on at about 10.5 L of 70 L.
        lowFuelPercent: 15,
        // App advisory above the 2GR-FE's warmed-up range of 80–100 °C.
        highCoolantCelsius: 105,
        // First red tick on the US 2010 V6 tachometer. This is a display marking.
        tachometerRedZone: 6300,
        // Broad app advisories for sustained running voltage, not Toyota service limits.
        chargingRange: 12...15.5,
        // US owner's manual, p. 436. Only use an independently confirmed reset counter.
        oilReminderMiles: (4500, 5000),
        // US 2010 owner's manual, pp. 491 and 493. Toyota rounds the two units separately.
        wheels: [
            Wheel(inches: 16, tireSize: "P215/60R16", coldPSI: 30, coldKPa: 210),
            Wheel(inches: 17, tireSize: "P215/55R17", coldPSI: 32, coldKPa: 220),
        ],
        estimatesFuelFromAirFlow: true,
        matches: { vin in
            // 2GR-FE sedan, model year A (2010), Georgetown or Tsutsumi.
            guard vin.value.suffix(6).allSatisfy(\.isNumber) else { return false }
            switch (vin.value.prefix(8), vin.value.dropFirst(9).prefix(2)) {
            case ("4T1BK3EK", "AU"), ("JTNBK3EK", "A3"): return true
            default: return false
            }
        })

    func coldTireKPa(_ psi: Int?) -> Double? {
        wheels.first { $0.coldPSI == psi }?.coldKPa
    }

    func alerts(_ choices: AlertPreferences, coldTirePSI: Int?, limits: AlarmLimits = .init())
        -> AlertSettings
    {
        var voltage = chargingRange
        if let range = voltage {
            let low = limits.lowVoltage ?? range.lowerBound
            let high = limits.highVoltage ?? range.upperBound
            if low + 0.5 <= high { voltage = low...high }
        }
        return AlertSettings(
            notifications: choices.notifications,
            fuelPercent: limits.fuel ?? lowFuelPercent,
            coolantCelsius: limits.coolant ?? highCoolantCelsius,
            pressureKPa: coldTireKPa(coldTirePSI),
            voltage: voltage,
            transmissionCelsius: limits.transmission,
            oilCelsius: limits.oil)
    }
}
