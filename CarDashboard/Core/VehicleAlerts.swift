import Foundation
import UserNotifications

struct AlertPreferences: Codable, Equatable {
    var lowFuel = false
    var checkEngine = false
    var highCoolant = false
    var lowPressure = false

    func changes(from old: Self) -> Set<VehicleAlert> {
        var changed = Set<VehicleAlert>()
        if lowFuel != old.lowFuel { changed.insert(.fuel) }
        if checkEngine != old.checkEngine { changed.insert(.engine) }
        if highCoolant != old.highCoolant { changed.insert(.coolant) }
        if lowPressure != old.lowPressure { changed.insert(.pressure) }
        return changed
    }
}

extension AlertPreferences {
    // Old limits indicate which alerts were on. They were shared across cars,
    // so the old tire threshold cannot establish any one car's door label.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let previous = try decoder.container(keyedBy: Previous.self)
        lowFuel =
            try values.decodeIfPresent(Bool.self, forKey: .lowFuel)
            ?? (previous.decodeIfPresent(Int.self, forKey: .fuelPercent) != nil)
        checkEngine = try values.decode(Bool.self, forKey: .checkEngine)
        highCoolant =
            try values.decodeIfPresent(Bool.self, forKey: .highCoolant)
            ?? (previous.decodeIfPresent(Int.self, forKey: .coolantCelsius) != nil)
        lowPressure =
            try values.decodeIfPresent(Bool.self, forKey: .lowPressure)
            ?? (previous.decodeIfPresent(Double.self, forKey: .pressureKPa) != nil)
    }

    private enum Previous: String, CodingKey {
        case fuelPercent, coolantCelsius, pressureKPa
    }
}

/// Effective limits for the connected vehicle. Missing limits leave the alert inactive.
struct AlertSettings {
    var fuelPercent: Int?
    var checkEngine = false
    var coolantCelsius: Int?
    var pressureKPa: Double?

    // Intervals are in seconds. The scheduler combines these with trip requirements.
    var backgroundIntervals: [Metric: TimeInterval] {
        coolantCelsius == nil ? [:] : [.coolant: 10]
    }
}

enum VehicleAlert: String, CaseIterable {
    case fuel, engine, coolant, pressure

    var sign: VehicleWarning {
        switch self {
        case .fuel: .init(name: "Low fuel", symbol: "fuelpump.fill")
        case .engine: .engine
        case .coolant: .init(name: "High coolant temperature", symbol: "thermometer.medium")
        case .pressure: .init(name: "Low tire pressure", symbol: "tirepressure")
        }
    }

    // Missing readings and small fluctuations never rearm an alert.
    func condition(_ value: Double, settings: AlertSettings) -> Bool? {
        switch self {
        case .fuel:
            guard let limit = settings.fuelPercent else { return false }
            if value <= Double(limit) { return true }
            return value >= Double(limit + 3) ? false : nil
        case .engine:
            return settings.checkEngine && value == 1
        case .coolant:
            guard let limit = settings.coolantCelsius else { return false }
            if value >= Double(limit) { return true }
            return value <= Double(limit - 3) ? false : nil
        case .pressure:
            guard let limit = settings.pressureKPa else { return false }
            if value < limit { return true }
            return value >= limit + 5 ? false : nil
        }
    }

    func message(_ value: Double, units: DisplayUnits) -> String {
        switch self {
        case .fuel: "Fuel remaining: \(Metric.fuel.format(value, units, includingUnit: true))."
        case .engine: "The vehicle reported the check engine light."
        case .coolant: "Coolant: \(Metric.coolant.format(value, units, includingUnit: true))."
        case .pressure:
            "Lowest reading: \(Metric.tirePressure.format(value, units, includingUnit: true))."
        }
    }
}

struct AlertMonitor {
    var notified: Set<VehicleAlert> = []
    private(set) var active: Set<VehicleAlert> = []

    mutating func reset(_ rules: Set<VehicleAlert>) {
        active.subtract(rules)
        notified.subtract(rules)
    }

    mutating func record(
        _ alert: VehicleAlert, value: Double?, settings: AlertSettings,
        complete: Bool = true, authorized: Bool = true
    ) -> Bool {
        guard let value, value.isFinite else { return false }
        guard let on = alert.condition(value, settings: settings) else { return false }
        if on {
            active.insert(alert)
            return authorized && notified.insert(alert).inserted
        }
        if complete {
            active.remove(alert)
            notified.remove(alert)
        }
        return false
    }
}

final class AlertNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AlertNotifications()

    private(set) var authorized = false

    func refresh() async -> UNAuthorizationStatus {
        let status = await UNUserNotificationCenter.current().notificationSettings()
            .authorizationStatus
        authorized = status == .authorized || status == .provisional
        return status
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func post(
        _ alert: VehicleAlert, message: String,
        completion: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        let content = UNMutableNotificationContent()
        content.title = alert.sign.name
        content.body = message
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "vehicle.\(alert.rawValue)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            Task { @MainActor in completion(error == nil) }
        }
    }
}
