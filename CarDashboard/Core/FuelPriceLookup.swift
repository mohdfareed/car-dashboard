import CoreLocation
import Foundation
import MapKit
import Observation

@Observable
final class FuelPriceLookup {
    enum Status: Error {
        case idle, updating, permission, unsupported, unavailable
    }

    private(set) var status = Status.idle
    private(set) var requestedAt = Date.distantPast
    private var lastCheck = Date.distantPast

    func requestUpdate() {
        requestedAt = .now
    }

    // The foreground view owns the task. A return from another app needn't repeat a lookup.
    func update(
        for session: VehicleSession, at now: Date = .now,
        lookup: (Bool) async throws -> GasPrice = FuelPriceLookup.fetch
    ) async {
        guard let local = session.preferences.localPricing else { return }
        let explicit = requestedAt > lastCheck
        if let price = local.estimate {
            if !price.isCurrent(at: now) {
                session.preferences.localPricing?.estimate = nil
            } else if !explicit && status == .idle && now.timeIntervalSince(lastCheck) < 6 * 3600 {
                return
            }
        }
        status = .updating
        defer {
            if session.preferences.localPricing == nil { status = .idle }
        }
        do {
            let price = try await lookup(explicit)
            guard !Task.isCancelled, session.preferences.localPricing != nil else { return }
            session.preferences.localPricing?.estimate = price
            status = .idle
        } catch {
            guard !Task.isCancelled, session.preferences.localPricing != nil else { return }
            status = error as? Status ?? .unavailable
            if status == .unsupported || status == .permission {
                session.preferences.localPricing?.estimate = nil
            }
        }
        lastCheck = now
    }

    private static func fetch(allowPrompt: Bool) async throws -> GasPrice {
        if !allowPrompt && CLLocationManager().authorizationStatus == .notDetermined {
            throw Status.permission
        }
        let location = try await currentLocation()
        try Task.checkCancellation()
        // Keep the point approximate even if the user enables precise access in iOS.
        let point = CLLocation(
            latitude: (location.coordinate.latitude * 100).rounded() / 100,
            longitude: (location.coordinate.longitude * 100).rounded() / 100)
        guard let request = MKReverseGeocodingRequest(location: point) else {
            throw Status.unavailable
        }
        request.preferredLocale = Locale(identifier: "en_US")
        guard let address = try await request.mapItems.first?.addressRepresentations else {
            throw Status.unavailable
        }
        let areas = GasPrice.areas(
            country: address.region?.identifier, cityWithState: address.cityWithContext(.short))
        guard !areas.isEmpty else { throw Status.unsupported }
        try Task.checkCancellation()
        // The same URL for every location. No coordinates, vehicle or account data.
        let url = URL(
            string: "https://www.eia.gov/petroleum/gasdiesel/includes/gas_diesel_rss.xml")!
        var feed = URLRequest(url: url, timeoutInterval: 15)
        feed.httpShouldHandleCookies = false
        let (data, response) = try await URLSession.shared.data(for: feed)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
            let price = GasPrice.estimate(from: data, areas: areas, at: .now)
        else { throw Status.unavailable }
        return price
    }

    // End location updates before geocoding. Reduced accuracy is requested in Info.plist.
    private static func currentLocation() async throws -> CLLocation {
        for try await update in CLLocationUpdate.liveUpdates() {
            try Task.checkCancellation()
            if update.authorizationDenied || update.authorizationDeniedGlobally
                || update.authorizationRestricted
            {
                throw Status.permission
            }
            if let fix = update.location, fix.horizontalAccuracy >= 0,
                abs(fix.timestamp.timeIntervalSinceNow) < 15 * 60
            {
                return fix
            }
            if update.locationUnavailable { throw Status.unavailable }
        }
        throw Status.unavailable
    }
}
