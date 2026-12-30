import Foundation
import Testing
import UIKit

@testable import CarDashboard

@MainActor
struct CarDashboardTests {
    @Test func embeddedWidgetSharesContainer() throws {
        let plugins = try #require(Bundle.main.builtInPlugInsURL)
        let widget = try #require(Bundle(url: plugins.appending(path: "CarDashboardWidget.appex")))
        let group = try #require(
            Bundle.main.object(forInfoDictionaryKey: "VehicleGroup") as? String)
        #expect(widget.object(forInfoDictionaryKey: "VehicleGroup") as? String == group)
        #expect(VehicleSnapshot.file != nil)
    }

    @Test func privacyResourcesShipWithApp() {
        #expect(Bundle.main.url(forResource: "Privacy", withExtension: "md") != nil)
        #expect(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy") != nil)
    }

    @Test func dashboardSymbolsExist() {
        let symbols = Metric.allCases.map(\.symbol) + VehicleAlert.allCases.map(\.sign.symbol)
        for symbol in Set(symbols) {
            #expect(UIImage(systemName: symbol) != nil, "Missing SF Symbol: \(symbol)")
        }
    }
}
