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
    var wheelInches: Int?
    // Keep pressure-only selections from earlier versions as manual overrides.
    var coldTirePSI: Int?

    var notifiedAlerts: [String]?
    var usesOilCounter: Bool?
    var oilChangedAt: Date?
    var oilIntervalMonths: Int?
    private var tireData: Data?
    private var dashboardData: Data?
    private var settingsData: Data?

    enum TireTarget: Hashable {
        case unset
        case wheel(Int)
        case manual(Int)
    }

    @MainActor var tireTarget: TireTarget {
        if let coldTirePSI { return .manual(coldTirePSI) }
        if let wheelInches { return .wheel(wheelInches) }
        return .unset
    }

    @MainActor var targetPSI: Int? {
        coldTirePSI ?? vehicle.profile.wheels.first { $0.inches == wheelInches }?.coldPSI
    }

    @MainActor var lastState: VehicleState? {
        get { dashboardData.flatMap { try? JSONDecoder().decode(VehicleState.self, from: $0) } }
        set { dashboardData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    @MainActor var settings: VehicleSettings? {
        get { settingsData.flatMap { try? JSONDecoder().decode(VehicleSettings.self, from: $0) } }
        set { settingsData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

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

    // Older profiles may have positions saved before the first stored pressure scan.
    @MainActor var tireSensorIDs: [Int] {
        lastTires?.sensors.map(\.id) ?? tireOrder?.sorted() ?? []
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
    private let defaults: UserDefaults
    private let selectionKey = "selectedVehicle"

    var selected: SavedVehicle? {
        get {
            let key =
                defaults.data(forKey: selectionKey) ?? defaults.data(forKey: "snapshotVehicle")
            return vehicles.first { $0.key == key } ?? vehicles.first
        }
        set { defaults.set(newValue?.key, forKey: selectionKey) }
    }
    private(set) var vehicles: [SavedVehicle] = []
    private(set) var unavailable = false

    init(store: ModelContainer?, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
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
        let removingSelection = selected === saved
        vehicles.removeAll { $0 === saved }
        if removingSelection { selected = vehicles.first }
        store?.mainContext.delete(saved)
        save()
    }
}
