import Foundation

/// One local summary shared by the app and its Home Screen extension.
struct VehicleSnapshot: Codable, Equatable {
    static let kind = "VehicleOverview"
    static let tireKind = "TirePressure"
    let date: Date
    let name: String
    let fuelPercent: Double?
    var range: String?
    var distance: String?
    var distanceUnit: String
    var economy: String?
    let voltage: String?
    let checkEngine: Bool?
    var tires: TireSample?
    var units: DisplayUnits?
    var trip: TripReadings?

    // Older summaries only stored formatted text and used one system for all readings.
    var displayUnits: DisplayUnits { units ?? (distanceUnit == "mi" ? .us : .metric) }

    struct TripReadings: Codable, Equatable {
        let rangeKilometers: Double?
        let distanceKilometers: Double?
        let litersPer100Kilometers: Double?
        let usesAirFlow: Bool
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
