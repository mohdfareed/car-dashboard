import Foundation
import Testing

@testable import CarDashboard

@MainActor
struct GasPriceTests {
    private let sample = """
        <rss><channel><item><title>Data For 12/21/26</title>
        <description><![CDATA[Regular Gasoline Retail Price<br/>
        (Dollars per Gallon)<br/>
        3.135 .... Central Atlantic<br/>
        3.199 .... New York  <br/>
        3.284 .... New York City<br/>
        -3.800 .... Ohio<br/>
        On-Highway Diesel Fuel Retail Price<br/>
        4.500 .... Midwest<br/>]]></description></item></channel></rss>
        """

    @Test func localAverageUsesTheClosestPublishedAreaAndOnlyRegularGas() throws {
        let now = try Date("2026-12-23T12:00:00Z", strategy: .iso8601)
        func price(_ place: String, days: Double = 0) -> GasPrice? {
            GasPrice.estimate(
                from: Data(sample.utf8), areas: GasPrice.areas(country: "US", cityWithState: place),
                at: now.addingTimeInterval(days * 86_400))
        }
        #expect(price("New York, NY")?.dollarsPerGallon == 3.284)
        #expect(price("Albany, NY")?.dollarsPerGallon == 3.199)
        #expect(price("Newark, NJ")?.dollarsPerGallon == 3.135)
        #expect(price("Cleveland, OH") == nil)
        #expect(price("Albany, NY", days: 14) == nil)
        #expect(price("Albany, NY", days: -5) == nil)
        #expect(GasPrice.areas(country: "CA", cityWithState: "Toronto, ON").isEmpty)
        #expect(GasPrice.areas(country: "US", cityWithState: nil).isEmpty)
        #expect(GasPrice.areas(country: "US", cityWithState: "Miami, OK") == ["Midwest"])
    }

    @Test func priceChangesReachTheWidgetAndPreserveTheCustomOverride() async throws {
        let id = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: id))
        let url = FileManager.default.temporaryDirectory.appending(path: id)
        defer {
            defaults.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: url.appendingPathExtension("appearance"))
        }
        let session = VehicleSession(defaults: defaults, snapshotURL: url)
        let date = Date.now.addingTimeInterval(-600)
        let snapshot = VehicleSnapshot(
            date: date, name: "Sample", fuelPercent: 50, distanceUnit: "mi",
            trip: .init(
                rangeKilometers: 350, distanceKilometers: 20, litersToFill: 35, litersUsed: 2))
        try snapshot.save(to: url)
        session.preferences.units = .us
        session.preferences.fuelPrice = 3.785411784
        #expect(session.preferences.effectivePricePerLiter == 1)
        session.preferences.localPricing = .init()
        #expect(session.preferences.effectivePricePerLiter == nil)
        let quote = GasPrice(area: "Texas", date: date, dollarsPerGallon: 3.25)
        await session.fuelPrices.update(for: session) { _ in quote }
        #expect(Preferences.load(from: defaults).localPricing?.estimate == quote)
        session.preferences.units = .metric
        #expect(session.units.fuelCurrency == "USD")
        let widget = try #require(VehicleSnapshot.load(from: url))
        #expect(widget.date == date)
        #expect(widget.fillCost == Metric.fillCost.format(35 * quote.pricePerLiter, session.units))
        #expect(widget.tripCost == Metric.tripCost.format(2 * quote.pricePerLiter, session.units))
        session.preferences.localPricing = nil
        #expect(session.preferences.fuelPrice == 1)
        #expect(session.fuelPriceStatus == "Manual")
        #expect(Preferences.load(from: defaults).localPricing == nil)
        #expect(session.units.fuelCurrency == nil)
        #expect(VehicleSnapshot.load(from: url)?.tripCost == Metric.tripCost.format(2, .metric))
    }

    @Test func lookupHandlesOfflineUseAndAChangeOfMindDuringRefresh() async throws {
        let id = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: id))
        defer { defaults.removePersistentDomain(forName: id) }
        let session = VehicleSession(defaults: defaults)
        let lookup = session.fuelPrices
        let now = Date.now.addingTimeInterval(-15 * 86_400)
        let price = GasPrice(area: "Florida", date: now, dollarsPerGallon: 3.50)
        session.preferences.pricePerLiter = 1.5
        await lookup.update(for: session) { _ in
            Issue.record("Custom pricing must not request location")
            return price
        }
        session.preferences.localPricing = .init()
        await lookup.update(for: session, at: now) { _ in price }
        await lookup.update(for: session, at: now.addingTimeInterval(60)) { _ in
            Issue.record("Returning immediately should reuse the price")
            return price
        }
        await lookup.update(for: session, at: now.addingTimeInterval(86_400)) { _ in
            throw URLError(.notConnectedToInternet)
        }
        #expect(session.preferences.effectivePricePerLiter == price.pricePerLiter)
        #expect(lookup.status == .unavailable)
        await lookup.update(for: session, at: now.addingTimeInterval(15 * 86_400)) { _ in
            throw URLError(.notConnectedToInternet)
        }
        #expect(session.preferences.effectivePricePerLiter == price.pricePerLiter)
        let reopened = VehicleSession(defaults: defaults)
        #expect(reopened.preferences.localPricing?.estimate == price)
        #expect(reopened.fuelPriceStatus == "Outdated")
        await lookup.update(for: session) { _ in
            session.preferences.localPricing = nil
            return price
        }
        #expect(session.preferences.effectivePricePerLiter == 1.5)
        #expect(session.preferences.localPricing == nil)
        #expect(lookup.status == .idle)
    }

    @Test func oneTimePermissionKeepsTheLastAverageUntilAnExplicitRefresh() async throws {
        let id = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: id))
        defer { defaults.removePersistentDomain(forName: id) }
        let first = VehicleSession(defaults: defaults)
        first.preferences.pricePerLiter = 1
        first.preferences.localPricing = .init()
        let original = GasPrice(area: "Colorado", date: .now, dollarsPerGallon: 3)
        await first.fuelPrices.update(for: first) { _ in original }
        #expect(first.fuelPriceStatus == "Current")

        let session = VehicleSession(defaults: defaults)
        #expect(session.fuelPriceStatus == "Saved")
        await session.fuelPrices.update(for: session) { allowPrompt in
            #expect(!allowPrompt)
            throw FuelPriceLookup.Status.permission
        }
        #expect(session.fuelPriceLabel == first.fuelPriceLabel)
        #expect(session.fuelPriceStatus == "Saved")
        #expect(session.preferences.effectivePricePerLiter == original.pricePerLiter)
        #expect(Preferences.load(from: defaults).localPricing?.estimate == original)
        #expect(session.preferences.pricePerLiter == 1)
        #expect(session.fuelPrices.status == .permission)
        let replacement = GasPrice(area: "Colorado", date: .now, dollarsPerGallon: 3.25)
        session.fuelPrices.requestUpdate()
        await session.fuelPrices.update(for: session) { allowPrompt in
            #expect(allowPrompt)
            return replacement
        }
        #expect(session.fuelPriceStatus == "Current")
        #expect(Preferences.load(from: defaults).localPricing?.estimate == replacement)
        #expect(
            Bundle.main.object(forInfoDictionaryKey: "NSLocationDefaultAccuracyReduced") as? Bool
                == true)
        #expect(
            Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") != nil)
    }
}
