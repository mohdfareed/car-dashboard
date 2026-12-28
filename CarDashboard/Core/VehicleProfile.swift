import Foundation

// These raw values are stored in preferences and in each saved vehicle.
enum Vehicle: String, CaseIterable, Codable {
    case generic, camry

    var profile: VehicleProfile {
        switch self {
        case .generic: .generic
        case .camry: .camry
        }
    }

    var name: String { profile.name }
    var details: String { profile.details }
    var tankLiters: Double? { profile.tankLiters }
    var ratedKmPerLiter: Double? { profile.ratedKmPerLiter }
}

struct VehicleProfile {
    let name: String
    let details: String
    let pickerTitle: String
    var manufacturer: String?
    var tankLiters: Double?
    var ratedKmPerLiter: Double?
    var lowFuelPercent: Int?
    var highCoolantCelsius: Int?
    var tachometerRedZone: Int?
    var chargingRange: ClosedRange<Double>?
    var oilReminderMiles: (soon: Int, due: Int)?
    var coldTirePressuresPSI: [Int] = []
    var estimatesFuelFromAirFlow = false
    var matches: (VIN) -> Bool = { _ in false }
    var requests: @MainActor (Set<AdapterFeature>) -> VehicleRequests? = { _ in nil }

    static let generic = Self(
        name: "My Car", details: "Standard OBD-II", pickerTitle: "Generic OBD-II")

    static let camry = Self(
        name: "Toyota Camry", details: "2010 · 3.5L V6 · US",
        pickerTitle: "2010 Toyota Camry V6 (US)", manufacturer: "Toyota",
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
        // The US V6 has different door labels for 16- and 17-inch wheels.
        coldTirePressuresPSI: [30, 32],
        estimatesFuelFromAirFlow: true,
        matches: { vin in
            // 2GR-FE sedan, model year A (2010), Georgetown or Tsutsumi.
            guard vin.value.suffix(6).allSatisfy(\.isNumber) else { return false }
            switch (vin.value.prefix(8), vin.value.dropFirst(9).prefix(2)) {
            case ("4T1BK3EK", "AU"), ("JTNBK3EK", "A3"): return true
            default: return false
            }
        },
        requests: { VehicleRequests.camry(features: $0) })

    func coldTireKPa(_ psi: Int?) -> Double? {
        guard let psi, coldTirePressuresPSI.contains(psi) else { return nil }
        return Double(psi) * 6.894757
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
