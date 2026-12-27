import Testing

@testable import CarDashboard

@MainActor
struct VehicleAlertTests {
    private let settings = AlertSettings(
        fuelPercent: 15, checkEngine: true, coolantCelsius: 110, pressureKPa: 200)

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
        _ = monitor.record(.pressure, value: 210, settings: settings)
        #expect(!monitor.active.contains(.pressure))
    }

    @Test func independentAlertsAndPermission() {
        var monitor = AlertMonitor()
        let denied = monitor.record(.engine, value: 1, settings: settings, authorized: false)
        #expect(!denied)
        let engine = monitor.record(.engine, value: 1, settings: settings)
        let coolant = monitor.record(.coolant, value: 110, settings: settings)
        #expect(engine && coolant)
        var changed = settings
        changed.fuelPercent = nil
        monitor.reset(changed.changes(from: settings))
        let repeated = monitor.record(.coolant, value: 111, settings: changed)
        #expect(!repeated)
        let sent = [1.0, 0, 1].map { monitor.record(.engine, value: $0, settings: changed) }
        #expect(sent == [false, false, true])
    }
}
