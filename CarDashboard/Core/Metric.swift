import Foundation

enum Category: String, CaseIterable {
    case vehicle = "Vehicle"
    case driving = "Driving"
    case engine = "Engine"
    case air = "Air & throttle"
    case fuel = "Fuel"
    case exhaust = "Emissions"

}

enum Metric: String, CaseIterable, Identifiable, Codable {
    case estimatedRange, fuelRemaining, fillCost, tripDistance, tripFuel, tripCost, economy

    static let calculated: [Metric] = [
        .estimatedRange, .fuelRemaining, .fillCost, .tripDistance, .tripFuel, .tripCost, .economy,
    ]
    static let sensors = allCases.filter { !$0.isCalculated }
    var isCalculated: Bool { Self.calculated.contains(self) }
    var usesFuelPrice: Bool { self == .fillCost || self == .tripCost }
    var usesFuelLevel: Bool {
        self == .fuelRemaining || self == .estimatedRange || self == .fillCost
    }
    var usesFuelRate: Bool {
        switch self {
        case .estimatedRange, .tripFuel, .tripCost, .economy: true
        default: false
        }
    }

    case gear, tirePressure, transmissionTemperature
    case speed, rpm, fuel, coolant, voltage, load, runTime, oil, ambient, intake, airFlow
    case manifold, barometric, throttle, relativeThrottle, pedal, timing, fuelPressure
    case shortTrim1, longTrim1, shortTrim2, longTrim2, purge, vaporPressure, fuelRate
    case oxygen1, oxygen2, lambda1, lambda2, catalyst1, catalyst2
    case absoluteLoad, commandedRatio, warmups, sinceClear, milDistance, milTime, sinceClearTime

    var id: Self { self }

    struct Definition {
        let name: String
        let category: Category
        let symbol: String
        let unit: String
        let range: ClosedRange<Double>
        let decimals: Int

        init(
            _ name: String, _ category: Category, _ symbol: String, _ unit: String = "%",
            _ range: ClosedRange<Double> = 0...100, digits: Int = 0
        ) {
            self.name = name
            self.category = category
            self.symbol = symbol
            self.unit = unit
            self.range = range
            self.decimals = digits
        }
    }

    var definition: Definition {
        switch self {
        case .gear: .init("Gear selector", .vehicle, "transmission", "")
        case .tirePressure: .init("Tire pressure", .vehicle, "tirepressure", "kPa")
        case .transmissionTemperature:
            .init("Transmission fluid", .vehicle, "thermometer.transmission", "°C", -40...160)
        case .estimatedRange: .init("Estimated range", .fuel, "road.lanes", "km", 0...900)
        case .fuelRemaining: .init("Fuel remaining", .fuel, "fuelpump.fill", "L", digits: 1)
        case .fillCost:
            .init(
                "Cost to fill", .fuel, "tag.fill", Locale.current.currencySymbol ?? "$", digits: 2)
        case .tripDistance:
            .init(
                "Trip distance", .driving, "point.topleft.down.to.point.bottomright.curvepath",
                "km", digits: 1)
        case .tripFuel: .init("Trip fuel", .fuel, "drop.fill", "L", digits: 2)
        case .tripCost:
            .init("Trip cost", .fuel, "banknote", Locale.current.currencySymbol ?? "$", digits: 2)
        case .economy: .init("Avg. economy", .fuel, "leaf.fill", "L/100 km", digits: 1)
        case .speed: .init("Speed", .driving, "speedometer", "km/h", 0...240)
        case .rpm:
            .init("Engine speed", .driving, "engine.combustion.fill", "rpm", 0...8000)
        case .fuel: .init("Fuel level", .driving, "fuelpump.fill")
        case .coolant: .init("Coolant", .engine, "thermometer.medium", "°C", 0...140)
        case .voltage: .init("Module voltage", .engine, "bolt.fill", "V", 0...18, digits: 1)
        case .load: .init("Engine load", .engine, "engine.combustion.fill")
        case .runTime: .init("Engine run time", .driving, "timer", "s", 0...7200)
        case .oil: .init("Oil temperature", .engine, "oilcan.fill", "°C", 0...160)
        case .ambient: .init("Outside air", .driving, "sun.max.fill", "°C", -40...60)
        case .intake: .init("Intake air", .air, "wind", "°C", -40...120)
        case .airFlow: .init("Mass air flow", .air, "wind", "g/s", 0...240, digits: 1)
        case .manifold:
            .init("Manifold pressure", .air, "gauge.with.dots.needle.33percent", "kPa", 0...120)
        case .barometric: .init("Barometric pressure", .air, "barometer", "kPa", 0...120)
        case .throttle: .init("Throttle", .air, "dial.medium.fill")
        case .relativeThrottle: .init("Relative throttle", .air, "dial.low.fill")
        case .pedal: .init("Accelerator pedal D", .air, "gauge.with.needle")
        case .timing: .init("Timing advance", .engine, "bolt.fill", "°", -60...60, digits: 1)
        case .fuelPressure: .init("Fuel pressure", .fuel, "fuelpump.fill", "kPa", 0...800)
        case .shortTrim1:
            .init("Short trim · Bank 1", .fuel, "plusminus", "%", -100...100, digits: 1)
        case .longTrim1: .init("Long trim · Bank 1", .fuel, "plusminus", "%", -100...100, digits: 1)
        case .shortTrim2:
            .init("Short trim · Bank 2", .fuel, "plusminus", "%", -100...100, digits: 1)
        case .longTrim2: .init("Long trim · Bank 2", .fuel, "plusminus", "%", -100...100, digits: 1)
        case .purge: .init("EVAP purge", .exhaust, "wind")
        case .vaporPressure: .init("EVAP pressure", .exhaust, "barometer", "Pa", -2000...2000)
        case .fuelRate: .init("Fuel rate", .fuel, "drop.fill", "L/h", 0...60, digits: 1)
        case .oxygen1:
            .init("O₂ voltage · B1S2", .exhaust, "waveform.path.ecg", "V", 0...1.4, digits: 3)
        case .oxygen2:
            .init("O₂ voltage · B2S2", .exhaust, "waveform.path.ecg", "V", 0...1.4, digits: 3)
        case .lambda1:
            .init("Air–fuel ratio · B1S1", .fuel, "waveform.path.ecg", "λ", 0...2, digits: 3)
        case .lambda2:
            .init("Air–fuel ratio · B2S1", .fuel, "waveform.path.ecg", "λ", 0...2, digits: 3)
        case .catalyst1: .init("Catalyst · Bank 1", .exhaust, "thermometer.high", "°C", 0...1000)
        case .catalyst2: .init("Catalyst · Bank 2", .exhaust, "thermometer.high", "°C", 0...1000)
        case .absoluteLoad: .init("Absolute load", .engine, "engine.combustion.fill", "%", 0...200)
        case .commandedRatio: .init("Commanded ratio", .fuel, "drop.fill", "λ", 0...2, digits: 3)
        case .warmups: .init("Warm-ups since clear", .exhaust, "thermometer.medium", "", 0...255)
        case .sinceClear: .init("Distance since clear", .exhaust, "road.lanes", "km", 0...65535)
        case .milDistance: .init("Distance with light on", .exhaust, "road.lanes", "km", 0...65535)
        case .milTime: .init("Time with light on", .exhaust, "clock.fill", "min", 0...65535)
        case .sinceClearTime: .init("Time since clear", .exhaust, "clock.fill", "min", 0...65535)
        }
    }

    var name: String { definition.name }
    var symbol: String { definition.symbol }

    func unit(_ units: DisplayUnits) -> String {
        if usesFuelPrice, units.fuelCurrency == "USD" { return "$" }
        return switch definition.unit {
        case "km/h" where units.distance == .miles: "mph"
        case "km" where units.distance == .miles: "mi"
        case "°C" where units.temperature == .fahrenheit: "°F"
        case "kPa": units.pressure.rawValue
        case "Pa" where units.pressureOverride != nil: units.pressure.rawValue
        case "L/h" where units.system == .us: "gal/h"
        case "L" where units.system == .us: "gal"
        case "L/100 km" where units.system == .us: "mpg"
        default: definition.unit
        }
    }

    func convert(_ value: Double, _ units: DisplayUnits) -> Double {
        if definition.unit == "kPa" { return units.pressure.convert(kPa: value) }
        if definition.unit == "Pa", let override = units.pressureOverride {
            return override.convert(kPa: value / 1000)
        }
        return switch unit(units) {
        case "mph", "mi": value / 1.609344
        case "°F": value * 1.8 + 32
        case "gal/h", "gal": value / units.litersPerFuelUnit
        case "mpg": value > 0 ? 100 * units.litersPerFuelUnit / (value * 1.609344) : 0
        default: value
        }
    }

    func scale(_ units: DisplayUnits) -> ClosedRange<Double> {
        if self == .speed && units.distance == .miles { return 0...160 }
        let range = definition.range
        return convert(range.lowerBound, units)...convert(range.upperBound, units)
    }

    func format(_ value: Double?, _ units: DisplayUnits, includingUnit: Bool = false) -> String {
        guard let value else { return "—" }
        if usesFuelPrice {
            return value.formatted(
                .currency(code: units.fuelCurrency ?? Locale.current.currency?.identifier ?? "USD")
                    .precision(.fractionLength(definition.decimals)))
        }
        let places =
            switch unit(units) {
            case "bar": definition.unit == "Pa" ? 4 : 2
            case "psi": definition.unit == "Pa" ? 3 : 1
            case "kPa" where definition.unit == "Pa": 2
            default: definition.decimals
            }
        let number = convert(value, units).formatted(
            .number.grouping(.never).precision(.fractionLength(places)))
        guard includingUnit, !unit(units).isEmpty else { return number }
        return "\(number) \(unit(units))"
    }
}
