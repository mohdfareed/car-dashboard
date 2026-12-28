import Foundation

/// Bands use the source reading, before unit conversion. Amber is a visual cue only.
struct ReadingLimits: Equatable {
    var low: Double?
    var high: Double?
    var margin: Double = 0

    func level(_ value: Double?) -> ReadingLevel {
        guard let value, value.isFinite else { return .normal }
        if let low, value <= low { return .critical }
        if let high, value >= high { return .critical }
        if let low, value <= low + margin { return .caution }
        if let high, value >= high - margin { return .caution }
        return .normal
    }
}

extension VehicleSession {
    func limits(for metric: Metric) -> ReadingLimits {
        switch metric {
        case .rpm:
            ReadingLimits(high: vehicle.profile.tachometerRedZone.map(Double.init), margin: 300)
        case .fuel:
            ReadingLimits(low: alerts.fuelPercent.map(Double.init), margin: 5)
        case .coolant:
            ReadingLimits(high: alerts.coolantCelsius.map(Double.init), margin: 5)
        case .oil:
            ReadingLimits(high: alerts.oilCelsius.map(Double.init), margin: 5)
        case .transmissionTemperature:
            ReadingLimits(high: alerts.transmissionCelsius.map(Double.init), margin: 5)
        default:
            ReadingLimits()
        }
    }

    func readingLevel(_ metric: Metric) -> ReadingLevel {
        if metric == .tirePressure {
            return alertMonitor.active.contains(.pressure) ? .critical : .normal
        }
        guard let value = readings[metric]?.value else { return .normal }
        if metric == .estimatedRange || metric == .fuelRemaining { return readingLevel(.fuel) }
        // Respect alarm hysteresis and the sustained running-voltage check.
        if alertMonitor.active.contains(where: { $0.metric == metric }) { return .critical }
        return limits(for: metric).level(value)
    }
}
