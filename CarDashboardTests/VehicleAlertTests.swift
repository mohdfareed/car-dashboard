import Foundation
import Testing

@testable import CarDashboard

@MainActor
struct VehicleAlertTests {
    private let enabled = AlertPreferences(
        lowFuel: true, checkEngine: true, highCoolant: true, lowPressure: true)

    private var settings: AlertSettings {
        VehicleProfile.camry.alerts(enabled, coldTirePSI: 30)
    }

    @Test func oldLimitsPreserveOnlyWhichAlertsWereEnabled() throws {
        let old = Data(
            #"{"fuelPercent":5,"checkEngine":true,"pressureKPa":195}"#.utf8)
        let choices = try JSONDecoder().decode(AlertPreferences.self, from: old)
        #expect(choices.lowFuel && choices.checkEngine && choices.lowPressure)
        #expect(!choices.highCoolant)
        let encoded = try JSONEncoder().encode(choices)
        #expect(try JSONDecoder().decode(AlertPreferences.self, from: encoded) == choices)
        let limits = VehicleProfile.camry.alerts(choices, coldTirePSI: nil)
        #expect(limits.fuelPercent == 15)
        #expect(limits.pressureKPa == nil)
        #expect(limits.backgroundIntervals.isEmpty)
    }

    @Test func thresholdsRequireAProfileAndConfirmedPressure() throws {
        let generic = VehicleProfile.generic.alerts(enabled, coldTirePSI: 32)
        #expect(generic.checkEngine)
        #expect(generic.fuelPercent == nil && generic.coolantCelsius == nil)
        #expect(generic.pressureKPa == nil && generic.backgroundIntervals.isEmpty)
        #expect(VehicleAlert.coolant.condition(104, settings: settings) != true)
        #expect(VehicleAlert.coolant.condition(105, settings: settings) == true)
        let pressure = try #require(settings.pressureKPa)
        #expect(VehicleAlert.pressure.condition(pressure, settings: settings) != true)
        #expect(VehicleAlert.pressure.condition(pressure - 1, settings: settings) == true)
        let higher = VehicleProfile.camry.alerts(enabled, coldTirePSI: 32)
        #expect(VehicleAlert.pressure.condition(pressure, settings: higher) == true)
    }

    @Test func fuelWaitsForRecoveryBeforeRepeating() {
        var monitor = AlertMonitor()
        let disabled = monitor.record(.fuel, value: 12, settings: AlertSettings())
        #expect(!disabled)
        let levels: [Double?] = [15, nil, 16, 14, 18, 14]
        let sent = levels.map { monitor.record(.fuel, value: $0, settings: settings) }
        #expect(sent == [true, false, false, false, false, true])
    }

    @Test func missingSensorsCannotClearLowPressure() {
        var monitor = AlertMonitor()
        let low = monitor.record(.pressure, value: 190, settings: settings, complete: false)
        #expect(low)
        _ = monitor.record(.pressure, value: 215, settings: settings, complete: false)
        #expect(monitor.active.contains(.pressure))
        _ = monitor.record(.pressure, value: 215, settings: settings)
        #expect(!monitor.active.contains(.pressure))
    }

    @Test func independentAlertsAndPermission() {
        var monitor = AlertMonitor()
        let denied = monitor.record(.engine, value: 1, settings: settings, authorized: false)
        #expect(!denied)
        let engine = monitor.record(.engine, value: 1, settings: settings)
        let coolant = monitor.record(.coolant, value: 110, settings: settings)
        #expect(engine && coolant)
        var choices = enabled
        choices.lowFuel = false
        monitor.reset(choices.changes(from: enabled))
        let changed = VehicleProfile.camry.alerts(choices, coldTirePSI: 30)
        let repeated = monitor.record(.coolant, value: 111, settings: changed)
        #expect(!repeated)
        let sent = [1.0, 0, 1].map { monitor.record(.engine, value: $0, settings: changed) }
        #expect(sent == [false, false, true])
    }
}
