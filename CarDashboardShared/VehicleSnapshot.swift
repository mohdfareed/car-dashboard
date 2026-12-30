import Foundation

enum ReadingLevel: String, Codable {
    case normal, caution, critical
}

struct VehicleWarning: Codable, Equatable {
    let name: String
    let symbol: String

    static let engine = Self(name: "Check engine", symbol: "engine.combustion.fill")
    static let abs = Self(name: "ABS", symbol: "abs.brakesignal")
    static let brake = Self(name: "Brake", symbol: "exclamationmark.brakesignal")
    static let slip = Self(name: "Slip indicator", symbol: "car.rear.and.tire.marks")
    static let airbag = Self(name: "Airbag", symbol: "figure.seated.side.left.airbag.on")
    static let skidBuzzer = Self(name: "Skid control buzzer", symbol: "speaker.wave.2.fill")
    static let oilReminder = Self(name: "Oil change light", symbol: "wrench.adjustable.fill")
    static let tireWarning = Self(
        name: "Tire pressure light", symbol: "exclamationmark.tirepressure")
    static let washerFluid = Self(
        name: "Low washer fluid", symbol: "windshield.front.and.fluid.and.spray")
    static let smartKey = Self(name: "Smart key", symbol: "key.car.radiowaves.forward.fill")
    static let fuelLight = Self(name: "Low fuel light", symbol: "fuelpump.fill")
    static let fuel = Self(name: "Low fuel", symbol: "fuelpump.fill")
    static let serviceSoon = Self(name: "Oil change soon", symbol: "wrench.fill")

    var level: ReadingLevel {
        switch self {
        case .engine, .abs, .slip, .skidBuzzer, .serviceSoon, .oilReminder, .washerFluid, .smartKey,
            .tireWarning:
            .caution
        default: .critical
        }
    }
}

extension Array where Element == VehicleWarning {
    var warningLevel: ReadingLevel {
        if isEmpty { return .normal }
        return contains { $0.level == .critical } ? .critical : .caution
    }
}

/// One local summary shared by the app and its Home Screen extension.
struct VehicleSnapshot: Codable, Equatable {
    static let kind = "VehicleOverview"
    let date: Date
    let name: String
    let fuelPercent: Double?
    var range: String?
    var distance: String?
    var distanceUnit: String
    var fillCost: String?
    var tripCost: String?
    var warnings: [VehicleWarning]?
    var fuelLevel: ReadingLevel?
    var fuelAttention: ReadingLevel {
        signs.contains(.fuel) || signs.contains(.fuelLight) ? .critical : fuelLevel ?? .normal
    }
    // Summaries from before the warning list stored just the engine lamp.
    var checkEngine: Bool?
    var signs: [VehicleWarning] { warnings ?? (checkEngine == true ? [.engine] : []) }
    static let diagnosticsURL = URL(string: "cardashboard://diagnostics")!
    var units: DisplayUnits?
    var trip: TripReadings?

    // Older summaries only stored formatted text and used one system for all readings.
    var displayUnits: DisplayUnits { units ?? (distanceUnit == "mi" ? .us : .metric) }

    struct TripReadings: Codable, Equatable {
        let rangeKilometers: Double?
        let distanceKilometers: Double?
        var litersToFill: Double?
        var litersUsed: Double?
    }

    static var file: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "VehicleGroup") as? String,
            let container = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        return container.appending(path: "Library/Caches/VehicleOverview.json")
    }

    static func load(from url: URL? = file) -> Self? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static func previewFile(for url: URL?) -> URL? {
        url?.appendingPathExtension("preview")
    }

    // Schedule the return to real data even if the app never comes back to the foreground.
    static func widgetTimeline(from url: URL? = file, at now: Date = .now)
        -> [(date: Date, snapshot: Self?)]
    {
        let real = load(from: url)
        if let preview = load(from: previewFile(for: url)),
            preview.date > (real?.date ?? .distantPast), preview.date <= now
        {
            let end = preview.date.addingTimeInterval(5 * 60)
            if now < end { return [(now, preview), (end, real)] }
        }
        return [(now, real)]
    }

    static func forWidget(from url: URL? = file) -> Self? {
        widgetTimeline(from: url).first?.snapshot
    }

    func save(to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
