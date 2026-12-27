import Foundation

/// One local summary shared by the app and its Home Screen extension.
struct VehicleSnapshot: Codable, Equatable {
    static let kind = "VehicleOverview"
    static let tireKind = "TirePressure"
    let date: Date
    let name: String
    let fuelPercent: Double?
    let range: String?
    let distance: String?
    let distanceUnit: String
    let economy: String?
    let voltage: String?
    let checkEngine: Bool?
    var tires: TireSample?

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
        #if targetEnvironment(simulator)
            url?.appendingPathExtension("preview")
        #else
            nil
        #endif
    }

    static func forWidget(from url: URL? = file) -> Self? {
        load(from: url) ?? load(from: previewFile(for: url))
    }

    func save(to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
