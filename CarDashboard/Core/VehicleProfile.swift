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

    func alerts(_ choices: AlertPreferences, coldTirePSI: Int?) -> AlertSettings {
        AlertSettings(
            fuelPercent: choices.lowFuel ? lowFuelPercent : nil,
            checkEngine: choices.checkEngine,
            coolantCelsius: choices.highCoolant ? highCoolantCelsius : nil,
            pressureKPa: choices.lowPressure ? coldTireKPa(coldTirePSI) : nil)
    }
}
