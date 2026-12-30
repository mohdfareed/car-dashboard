import Foundation
import WidgetKit

extension VehicleSnapshot {
    mutating func apply(_ units: DisplayUnits, price: Double?) {
        self.units = units
        // Leave earlier snapshots' numbers and labels together until a fresh reading arrives.
        guard let trip else { return }
        distanceUnit = Metric.tripDistance.unit(units)
        distance = trip.distanceKilometers.map { Metric.tripDistance.format($0, units) }
        range = trip.rangeKilometers.map { Metric.estimatedRange.format($0, units) }
        fillCost = Trip.cost(liters: trip.litersToFill, pricePerLiter: price)
            .map { Metric.fillCost.format($0, units) }
        tripCost = Trip.cost(liters: trip.litersUsed, pricePerLiter: price)
            .map { Metric.tripCost.format($0, units) }
    }
}

/// App-side storage. A simulation preview has its own file and never becomes a trip.
final class WidgetStore {
    private let url: URL
    private let defaults: UserDefaults
    private var previewURL: URL? { VehicleSnapshot.previewFile(for: url) }
    private var latest: (snapshot: VehicleSnapshot, vehicleKey: Data?)?
    private var lastSave: Date?
    var vehicleKey: Data? { defaults.data(forKey: "snapshotVehicle") }

    init(url: URL, defaults: UserDefaults) {
        self.url = url
        self.defaults = defaults
    }

    // Retain the last good reading through missed replies. Warnings bypass both throttles.
    func capture(
        warnings: [VehicleWarning], vehicleKey: Data?, makeSnapshot: (Date) -> VehicleSnapshot?
    ) {
        let now = Date.now
        if let latest, now.timeIntervalSince(latest.snapshot.date) < 1,
            latest.snapshot.signs == warnings
        {
            return
        }
        guard let snapshot = makeSnapshot(now) else { return }
        let changed = (latest?.snapshot.signs ?? []) != warnings
        latest = (snapshot, vehicleKey)
        if changed { save(final: true) }
    }

    func save(final: Bool = false) {
        guard let (snapshot, key) = latest else { return }
        if let lastSave,
            snapshot.date == lastSave || (!final && snapshot.date.timeIntervalSince(lastSave) < 300)
        {
            return
        }
        guard (try? snapshot.save(to: url)) != nil else { return }
        defaults.set(key, forKey: "snapshotVehicle")
        lastSave = snapshot.date
        reload()
    }

    func resetTrip() {
        latest = nil
        lastSave = nil
    }

    func savedSnapshot(for key: Data) -> VehicleSnapshot? {
        vehicleKey == key ? VehicleSnapshot.load(from: url) : nil
    }

    func showSaved(_ snapshot: VehicleSnapshot?, for key: Data) {
        guard let snapshot else {
            if vehicleKey != key { clear() }
            return
        }
        guard snapshot != savedSnapshot(for: key), (try? snapshot.save(to: url)) != nil else {
            return
        }
        defaults.set(key, forKey: "snapshotVehicle")
        reload()
    }

    func showPreview(_ snapshot: VehicleSnapshot?) {
        guard let previewURL, let snapshot, (try? snapshot.save(to: previewURL)) != nil
        else { return }
        reload()
    }

    func clearPreview() {
        guard let previewURL, (try? FileManager.default.removeItem(at: previewURL)) != nil
        else { return }
        reload()
    }

    func clear() {
        resetTrip()
        defaults.removeObject(forKey: "snapshotVehicle")
        try? FileManager.default.removeItem(at: url)
        if let previewURL { try? FileManager.default.removeItem(at: previewURL) }
        reload()
    }

    func updateAppearance(_ preferences: Preferences) {
        let style = DashboardAppearance(theme: preferences.appearance, color: preferences.color)
        guard style != DashboardAppearance.load(beside: url),
            (try? style.save(beside: url)) != nil
        else { return }
        reload()
    }

    func updateSummary(units: DisplayUnits, price: Double?) {
        latest?.snapshot.apply(units, price: price)
        for case let file? in [url, previewURL] {
            guard let saved = VehicleSnapshot.load(from: file) else { continue }
            var snapshot = saved
            snapshot.apply(units, price: price)
            guard snapshot != saved else { continue }
            if (try? snapshot.save(to: file)) != nil { reload() }
        }
    }

    private func reload() {
        if url == VehicleSnapshot.file {
            WidgetCenter.shared.reloadTimelines(ofKind: VehicleSnapshot.kind)
        }
    }
}
