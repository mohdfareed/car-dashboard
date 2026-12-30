import Foundation

struct AlertPreferences: Codable, Equatable {
    var notifications: Set<VehicleAlert> = []

    subscript(alert: VehicleAlert) -> Bool {
        get { notifications.contains(alert) }
        set {
            if newValue { notifications.insert(alert) } else { notifications.remove(alert) }
        }
    }
}

extension AlertPreferences {
    // Preserve both previous preference formats. Old pressure limits were shared
    // by every car and cannot establish the current vehicle's door label.
    private enum Previous: String, CodingKey {
        case lowFuel, checkEngine, highCoolant, lowPressure, fuelPercent, coolantCelsius,
            pressureKPa
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let saved = try values.decodeIfPresent([String].self, forKey: .notifications) {
            notifications = Set(saved.compactMap(VehicleAlert.init(rawValue:)))
            return
        }
        let old = try decoder.container(keyedBy: Previous.self)
        self[.fuel] =
            try old.decodeIfPresent(Bool.self, forKey: .lowFuel)
            ?? (old.decodeIfPresent(Int.self, forKey: .fuelPercent) != nil)
        self[.engine] = try old.decodeIfPresent(Bool.self, forKey: .checkEngine) ?? false
        self[.coolant] =
            try old.decodeIfPresent(Bool.self, forKey: .highCoolant)
            ?? (old.decodeIfPresent(Int.self, forKey: .coolantCelsius) != nil)
        self[.pressure] =
            try old.decodeIfPresent(Bool.self, forKey: .lowPressure)
            ?? (old.decodeIfPresent(Double.self, forKey: .pressureKPa) != nil)
    }
}

/// Optional overrides for one profile. Temperature limits are always stored in °C.
struct AlarmLimits: Codable, Equatable {
    var fuel: Int?
    var coolant: Int?
    var oil: Int?
    var transmission: Int?
    var lowVoltage: Double?
    var highVoltage: Double?
}

struct AlertSettings {
    var notifications: Set<VehicleAlert> = []
    var fuelPercent: Int?
    var coolantCelsius: Int?
    var pressureKPa: Double?
    var voltage: ClosedRange<Double>?
    var transmissionCelsius: Int?
    var oilCelsius: Int?

    // Disabled notifications never hide an alarm. They only save extra background reads.
    var backgroundIntervals: [Metric: TimeInterval] {
        var intervals: [Metric: TimeInterval] = [:]
        if notifications.contains(.coolant), coolantCelsius != nil { intervals[.coolant] = 10 }
        if notifications.contains(.voltage), voltage != nil { intervals[.voltage] = 8 }
        if notifications.contains(.oil), oilCelsius != nil { intervals[.oil] = 10 }
        return intervals
    }
}

// Raw values are also keys in a car's saved indicator readings.
enum VehicleAlert: String, CaseIterable, Codable, CodingKeyRepresentable, Identifiable {
    case engine, abs, brake, slip, airbag, skidBuzzer, electronicBrake
    case chargingSystem, oilPressure, oilReminder, tireWarning, washerFluid, doorOpen
    case fuelLight, driverBelt, passengerBelt, masterWarning, smartKey

    case fuel, pressure, coolant, voltage, transmission, oil
    case serviceSoon, serviceDue

    var id: Self { self }
    static let sensors = allCases.filter(\.isSensor)
    var isSensor: Bool { metric == nil && !isMaintenance }
    var isMaintenance: Bool { self == .serviceSoon || self == .serviceDue }

    var sign: VehicleWarning {
        switch self {
        case .engine: .engine
        case .abs: .abs
        case .brake: .brake
        case .slip: .slip
        case .airbag: .airbag
        case .skidBuzzer: .skidBuzzer
        case .electronicBrake:
            .init(name: "Electronic brake control", symbol: "exclamationmark.brakesignal")
        case .chargingSystem: .init(name: "Charging system", symbol: "minus.plus.batteryblock.fill")
        case .oilPressure: .init(name: "Low oil pressure", symbol: "oilcan.fill")
        case .oilReminder: .oilReminder
        case .tireWarning: .tireWarning
        case .washerFluid: .washerFluid
        case .doorOpen: .init(name: "Door open", symbol: "car.top.door.front.left.open")
        case .fuelLight: .fuelLight
        case .driverBelt: .init(name: "Driver seat belt", symbol: "figure.seated.seatbelt")
        case .passengerBelt:
            .init(name: "Front passenger seat belt", symbol: "figure.seated.seatbelt")
        case .masterWarning: .init(name: "Master warning", symbol: "exclamationmark.triangle.fill")
        case .smartKey: .smartKey
        case .fuel: .fuel
        case .coolant: .init(name: "High coolant temperature", symbol: "thermometer.medium")
        case .pressure: .init(name: "Low tire pressure", symbol: "tirepressure")
        case .voltage: .init(name: "Charging voltage", symbol: "battery.25percent")
        case .transmission:
            .init(name: "High transmission temperature", symbol: "thermometer.transmission")
        case .oil: .init(name: "High oil temperature", symbol: "oilcan.and.thermometer.fill")
        case .serviceSoon: .serviceSoon
        case .serviceDue: .init(name: "Oil change due", symbol: "wrench.fill")
        }
    }

    var metric: Metric? {
        switch self {
        case .fuel: .fuel
        case .coolant: .coolant
        case .pressure: .tirePressure
        case .voltage: .voltage
        case .transmission: .transmissionTemperature
        case .oil: .oil
        default: nil
        }
    }

    // A nil result preserves the last state across small fluctuations.
    func condition(_ value: Double, settings: AlertSettings) -> Bool? {
        func hot(_ limit: Int?) -> Bool? {
            guard let limit else { return false }
            if value >= Double(limit) { return true }
            return value <= Double(limit - 3) ? false : nil
        }
        switch self {
        case .fuel:
            guard let limit = settings.fuelPercent else { return false }
            if value <= Double(limit) { return true }
            return value >= Double(limit + 3) ? false : nil
        case .coolant: return hot(settings.coolantCelsius)
        case .transmission: return hot(settings.transmissionCelsius)
        case .oil: return hot(settings.oilCelsius)
        case .pressure:
            guard let limit = settings.pressureKPa else { return false }
            if value < limit { return true }
            return value >= limit + 5 ? false : nil
        case .voltage:
            guard let range = settings.voltage else { return false }
            if !range.contains(value) { return true }
            return value >= range.lowerBound + 0.2 && value <= range.upperBound - 0.2 ? false : nil
        default: return value == 1
        }
    }

    func message(_ value: Double, units: DisplayUnits) -> String {
        if let metric {
            return "\(metric.name): \(metric.format(value, units, includingUnit: true))."
        }
        if isMaintenance { return "Check the oil reminder in Diagnostics → Maintenance." }
        return "Reported by the vehicle."
    }
}

@Observable
final class AlertMonitor {
    var notified: Set<VehicleAlert> = []
    private(set) var active: Set<VehicleAlert>

    init(active: Set<VehicleAlert> = []) {
        self.active = active
    }
    private var excursion: (low: Bool, start: Date, last: Date)?

    func reset(_ rules: Set<VehicleAlert>) {
        active.subtract(rules)
        notified.subtract(rules)
        if rules.contains(.voltage) { excursion = nil }
    }

    func interruptVoltage() { excursion = nil }

    // Control-module voltage is an advisory, not a battery or alternator diagnosis.
    // Require fresh engine speed and uninterrupted samples on the same side of the range.
    func sustainedVoltage(
        _ value: Double?, rpm: Double?, settings: AlertSettings, at now: Date
    ) -> Double? {
        guard let rpm, rpm > 500, let range = settings.voltage, let value,
            value.isFinite, value > 0, value < 32
        else {
            excursion = nil
            return nil
        }
        guard !range.contains(value) else {
            excursion = nil
            return value
        }
        let low = value < range.lowerBound
        if let previous = excursion, previous.low == low,
            (0...15).contains(now.timeIntervalSince(previous.last))
        {
            excursion = (low, previous.start, now)
            return now.timeIntervalSince(previous.start) >= 30 ? value : nil
        }
        excursion = (low, now, now)
        return nil
    }

    func record(
        _ alert: VehicleAlert, value: Double?, settings: AlertSettings,
        complete: Bool = true, authorized: Bool = true
    ) -> Bool {
        guard let value, value.isFinite, let on = alert.condition(value, settings: settings)
        else { return false }
        if on {
            if !active.contains(alert) { active.insert(alert) }
            return authorized && settings.notifications.contains(alert)
                && notified.insert(alert).inserted
        }
        // A calendar change can remove a visible reminder while we wait for the
        // vehicle counter. Keep the notification latch until both inputs are known.
        if (complete || alert.isMaintenance) && active.contains(alert) { active.remove(alert) }
        if complete && notified.contains(alert) { notified.remove(alert) }
        return false
    }
}
