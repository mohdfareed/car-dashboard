import SwiftUI
import Testing
import UIKit

@testable import CarDashboard

struct CarDashboardTests {
    @Test @MainActor
    func embeddedWidgetSharesContainer() throws {
        let identifier = try #require(Bundle.main.bundleIdentifier)
        let plugins = try #require(Bundle.main.builtInPlugInsURL)
        let bundle = try #require(Bundle(url: plugins.appending(path: "CarDashboardWidget.appex")))
        #expect(bundle.bundleIdentifier == identifier + ".Widget")
        for target in [Bundle.main, bundle] {
            #expect(
                target.object(forInfoDictionaryKey: "VehicleGroup") as? String == "group."
                    + identifier)
        }
        #expect(VehicleSnapshot.file != nil)
    }

    @Test @MainActor
    func aboutArtworkAndPrivacyResources() throws {
        for asset in ["IconDial", "IconNeedle"] {
            let image = try #require(UIImage(named: asset))
            #expect(image.size.width >= 276)
            #expect(image.size.width == image.size.height)
        }
        #expect(Bundle.main.url(forResource: "Privacy", withExtension: "md") != nil)
        let url = try #require(
            Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let manifest = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: url), format: nil)
        let entries = (manifest as? [String: Any])?["NSPrivacyAccessedAPITypes"] as? [[String: Any]]
        #expect(
            entries?.contains {
                $0["NSPrivacyAccessedAPIType"] as? String
                    == "NSPrivacyAccessedAPICategoryUserDefaults"
                    && ($0["NSPrivacyAccessedAPITypeReasons"] as? [String])?.contains("CA92.1")
                        == true
            } == true)
    }
}
