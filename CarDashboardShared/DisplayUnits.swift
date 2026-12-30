import Foundation

enum TemperatureUnit: String, Codable, CaseIterable {
    case celsius = "Celsius"
    case fahrenheit = "Fahrenheit"
}

enum DistanceUnit: String, Codable, CaseIterable {
    case kilometers = "Kilometers"
    case miles = "Miles"
}

enum PressureUnit: String, Codable, CaseIterable {
    case psi, kPa, bar

    func convert(kPa: Double) -> Double {
        switch self {
        case .psi: kPa / 6.894757
        case .kPa: kPa
        case .bar: kPa / 100
        }
    }
}

/// Resolved once per settings change, independently of the vehicle's metric readings.
struct DisplayUnits: Codable, Equatable {
    let system: Locale.MeasurementSystem
    var temperature: TemperatureUnit
    var distance: DistanceUnit
    var fuelCurrency: String?
    var pressureOverride: PressureUnit?

    static let metric = Self(system: .metric, temperature: .celsius, distance: .kilometers)
    static let us = Self(system: .us, temperature: .fahrenheit, distance: .miles)

    var pressure: PressureUnit {
        pressureOverride ?? (system == .us || system == .uk ? .psi : .kPa)
    }
    var litersPerFuelUnit: Double { system == .us ? 3.785411784 : 1 }
}
