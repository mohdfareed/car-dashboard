import CryptoKit
import Foundation
import SwiftData

@Model
final class SavedVehicle {
    var key = Data()
    var suffix = ""
    var profile = ""
    var distance = 0.0
    var fuel = 0.0
    var tireOrder: [Int]?
    var coldTirePSI: Int?
    var notifiedAlerts: [String]?
    var usesOilCounter: Bool?
    var oilChangedAt: Date?
    var oilIntervalMonths: Int?
    private var tireData: Data?

    @MainActor var lastTires: TireSample? {
        get {
            guard let tireData,
                var sample = try? JSONDecoder().decode(TireSample.self, from: tireData)
            else { return nil }
            sample.order = tireOrder
            return sample
        }
        set { tireData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var vehicle: Vehicle { Vehicle(rawValue: profile) ?? .generic }

    init(vin: VIN, key: Data) {
        self.key = key
        suffix = String(vin.value.suffix(4))
        profile = (vin.vehicle ?? .generic).rawValue
    }
}

/// Keep the store in the app's container, separate from the widgets' App Group.
@Observable
final class VehicleHistory {
    static let localStore = try? ModelContainer(
        for: SavedVehicle.self,
        configurations: ModelConfiguration(
            "Vehicles", groupContainer: .none, cloudKitDatabase: .none))

    private let store: ModelContainer?
    private(set) var vehicles: [SavedVehicle] = []
    private(set) var unavailable = false

    init(store: ModelContainer?) {
        self.store = store
        guard let store,
            let saved = try? store.mainContext.fetch(FetchDescriptor<SavedVehicle>())
        else {
            unavailable = true
            return
        }
        vehicles = saved
    }

    func match(_ vin: VIN) -> SavedVehicle? {
        guard let store, !unavailable else { return nil }
        let key = Data(SHA256.hash(data: Data(vin.value.utf8)))
        if let saved = vehicles.first(where: { $0.key == key }) { return saved }
        let saved = SavedVehicle(vin: vin, key: key)
        store.mainContext.insert(saved)
        vehicles.append(saved)
        save()
        return saved
    }

    func save() {
        guard let context = store?.mainContext, context.hasChanges else { return }
        do {
            try context.save()
            unavailable = false
        } catch {
            unavailable = true
        }
    }

    func remove(_ saved: SavedVehicle) {
        vehicles.removeAll { $0 === saved }
        store?.mainContext.delete(saved)
        save()
    }
}
