import Foundation

enum TemperatureUnit: String, Codable, CaseIterable {
    case celsius = "Celsius"
    case fahrenheit = "Fahrenheit"
}

enum DistanceUnit: String, Codable, CaseIterable {
    case kilometers = "Kilometers"
    case miles = "Miles"
}

/// Resolved once per settings change, independently of the vehicle's metric readings.
struct DisplayUnits: Codable, Equatable {
    let system: Locale.MeasurementSystem
    var temperature: TemperatureUnit
    var distance: DistanceUnit
    var fuelCurrency: String?

    static let metric = Self(system: .metric, temperature: .celsius, distance: .kilometers)
    static let us = Self(system: .us, temperature: .fahrenheit, distance: .miles)

    var usesPSI: Bool { system == .us || system == .uk }
    var litersPerFuelUnit: Double { system == .us ? 3.785411784 : 1 }
}
