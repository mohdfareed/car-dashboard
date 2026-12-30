import Foundation
import SwiftData

@testable import CarDashboard

/// Swift Testing creates a fresh suite instance for each test. Keep its settings and
/// files together so reopening a session can share them without affecting other tests.
final class TestStorage {
    private let name = UUID().uuidString
    let defaults: UserDefaults

    var directory: URL { FileManager.default.temporaryDirectory.appending(path: name) }
    var snapshotURL: URL { directory.appending(path: "VehicleOverview.json") }

    init() {
        defaults = UserDefaults(suiteName: name)!
    }

    @MainActor func makeHistoryStore() throws -> ModelContainer {
        try ModelContainer(
            for: SavedVehicle.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    deinit {
        defaults.removePersistentDomain(forName: name)
        try? FileManager.default.removeItem(at: directory)
    }
}
