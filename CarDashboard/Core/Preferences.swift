import Foundation

enum UnitSystem: String, CaseIterable, Codable {
    case system = "System"
    case metric = "Metric"
    case us = "US"
}

// Keep the original stored measurement names so existing dashboard layouts still load.
enum DashboardWidget: RawRepresentable, Identifiable, Hashable, Codable {
    case gauge(Metric)
    case calculation(Metric)
    case counter(Metric)
    case pair(Metric, Metric)
    case gear, tires

    init(_ metric: Metric) {
        switch metric {
        case .gear: self = .gear
        case .tirePressure: self = .tires
        case .runTime, .warmups: self = .counter(metric)
        case .tripDistance, .tripCost: self = .pair(.tripDistance, .tripCost)
        case .tripFuel, .economy: self = .pair(.tripFuel, .economy)
        case .shortTrim1, .shortTrim2: self = .pair(.shortTrim1, .shortTrim2)
        case .longTrim1, .longTrim2: self = .pair(.longTrim1, .longTrim2)
        case .oxygen1, .oxygen2: self = .pair(.oxygen1, .oxygen2)
        case .lambda1, .lambda2: self = .pair(.lambda1, .lambda2)
        case .catalyst1, .catalyst2: self = .pair(.catalyst1, .catalyst2)
        case .sinceClear, .sinceClearTime: self = .pair(.sinceClear, .sinceClearTime)
        case .milDistance, .milTime: self = .pair(.milDistance, .milTime)
        default: self = metric.isCalculated ? .calculation(metric) : .gauge(metric)
        }
    }

    init?(rawValue: String) {
        guard let metric = Metric(rawValue: rawValue) else { return nil }
        self.init(metric)
    }

    var metric: Metric {
        switch self {
        case .gauge(let metric), .calculation(let metric), .counter(let metric),
            .pair(let metric, _):
            metric
        case .gear: .gear
        case .tires: .tirePressure
        }
    }

    var metrics: [Metric] {
        if case .pair(let first, let second) = self { return [first, second] }
        return [metric]
    }

    static let catalog = Metric.allCases.filter { Self($0).metric == $0 }.map { Self($0) }

    var rawValue: String { metric.rawValue }
    var id: Self { self }
}

/// These are the choices that follow one vehicle. Display units and prices are app-wide.
struct VehicleSettings: Codable, Equatable {
    var widgets = Preferences.initialWidgets
    var alerts = AlertPreferences()
    var alarmLimits: [String: AlarmLimits]?
}

struct Preferences: Codable {
    static let initialWidgets: [DashboardWidget] = [
        .gauge(.speed), .gauge(.rpm), .gauge(.fuel), .gauge(.coolant), .gauge(.voltage),
    ]

    var vehicle: Vehicle?
    // Keep the existing custom price even while using a local average.
    var pricePerLiter: Double?
    var localPricing: LocalPricing?

    struct LocalPricing: Codable {
        var estimate: GasPrice?
    }

    var effectivePricePerLiter: Double? {
        if let localPricing { return localPricing.estimate?.pricePerLiter }
        return pricePerLiter
    }

    var fuelPrice: Double? {
        get { pricePerLiter.map { $0 * displayUnits().litersPerFuelUnit } }
        set {
            pricePerLiter = newValue.flatMap {
                $0.isFinite && $0 > 0 ? $0 / displayUnits().litersPerFuelUnit : nil
            }
        }
    }
    var widgets = initialWidgets
    var appearance = Appearance.system
    var color = DialColor.blue
    var units = UnitSystem.system
    var temperatureOverride: TemperatureUnit?
    var distanceOverride: DistanceUnit?
    var pressureOverride: PressureUnit?
    var keepAwake = false
    var drive = Drive.city
    var alarmLimits: [String: AlarmLimits]?
    private var alertSettings: AlertPreferences?
    var alerts: AlertPreferences {
        get { alertSettings ?? AlertPreferences() }
        set { alertSettings = newValue }
    }

    var vehicleSettings: VehicleSettings {
        get { VehicleSettings(widgets: widgets, alerts: alerts, alarmLimits: alarmLimits) }
        set {
            widgets = newValue.widgets.isEmpty ? Self.initialWidgets : newValue.widgets
            alerts = newValue.alerts
            alarmLimits = newValue.alarmLimits
        }
    }

    func displayUnits(for locale: Locale = .current) -> DisplayUnits {
        var resolved: DisplayUnits
        switch units {
        case .system:
            resolved = DisplayUnits(
                system: locale.measurementSystem,
                temperature: UnitTemperature(forLocale: locale, usage: .general) == .fahrenheit
                    ? .fahrenheit : .celsius,
                distance: UnitLength(forLocale: locale, usage: .road) == .miles
                    ? .miles : .kilometers)
        case .metric: resolved = .metric
        case .us: resolved = .us
        }
        if let temperatureOverride { resolved.temperature = temperatureOverride }
        if let distanceOverride { resolved.distance = distanceOverride }
        resolved.pressureOverride = pressureOverride
        if localPricing != nil { resolved.fuelCurrency = "USD" }
        return resolved
    }

    mutating func toggle(_ metric: Metric) {
        let widget = DashboardWidget(metric)
        if widgets.contains(widget) {
            if widgets.count > 1 { widgets.removeAll { $0 == widget } }
        } else {
            widgets.append(widget)
        }
    }

    static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: "preferences"),
            var saved = try? JSONDecoder().decode(Self.self, from: data),
            !saved.widgets.isEmpty
        else { return Self() }
        // Two formerly separate readings may now map to one tile. Retain its first position.
        var seen = Set<DashboardWidget>()
        saved.widgets = saved.widgets.filter { seen.insert($0).inserted }
        return saved
    }

    func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: "preferences")
    }
}
