import Foundation

enum Appearance: String, CaseIterable, Codable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
}

enum DialColor: String, CaseIterable, Codable {
    case blue = "Blue"
    case cyan = "Cyan"
    case teal = "Teal"
    case mint = "Mint"
    case green = "Green"
    case indigo = "Indigo"
    case purple = "Purple"
    case pink = "Pink"
    case red = "Red"
    case orange = "Orange"
}

// Keep the original stored measurement names so existing dashboard layouts still load.
enum DashboardWidget: RawRepresentable, Identifiable, Hashable, Codable {
    case gauge(Metric)
    case calculation(Metric)
    case gear, tires

    init(_ metric: Metric) {
        switch metric {
        case .gear: self = .gear
        case .tirePressure: self = .tires
        default: self = metric.isCalculated ? .calculation(metric) : .gauge(metric)
        }
    }

    init?(rawValue: String) {
        guard let metric = Metric(rawValue: rawValue) else { return nil }
        self.init(metric)
    }

    var metric: Metric {
        switch self {
        case .gauge(let metric), .calculation(let metric): metric
        case .gear: .gear
        case .tires: .tirePressure
        }
    }

    var rawValue: String { metric.rawValue }
    var id: Self { self }
}

struct Preferences: Codable {
    static let initialWidgets: [DashboardWidget] = [
        .gauge(.speed), .gauge(.rpm), .gauge(.fuel), .gauge(.coolant), .gauge(.voltage),
    ]

    var vehicle: Vehicle?
    var pricePerLiter: Double?
    var fuelPrice: Double? {
        get { pricePerLiter.map { $0 * (units == .us ? 3.785411784 : 1) } }
        set {
            pricePerLiter = newValue.flatMap {
                $0.isFinite && $0 > 0 ? $0 / (units == .us ? 3.785411784 : 1) : nil
            }
        }
    }
    var widgets = initialWidgets
    var appearance = Appearance.system
    var color = DialColor.blue
    var units = UnitSystem.local
    var keepAwake = false
    var drive = Drive.city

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
            let saved = try? JSONDecoder().decode(Self.self, from: data),
            !saved.widgets.isEmpty, saved.widgets.count == Set(saved.widgets).count
        else { return Self() }
        return saved
    }

    func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: "preferences")
    }
}
