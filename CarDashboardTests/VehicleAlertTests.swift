import Foundation
import Testing

@testable import CarDashboard

@MainActor
struct VehicleAlertTests {
    private let storage = TestStorage()

    private let enabled = AlertPreferences(
        notifications: [.fuel, .engine, .coolant, .pressure])

    private var settings: AlertSettings {
        VehicleProfile.camry.alerts(enabled, coldTirePSI: 30)
    }

    @Test func oldLimitsPreserveOnlyWhichAlertsWereEnabled() throws {
        let old = Data(
            #"{"fuelPercent":5,"checkEngine":true,"pressureKPa":195}"#.utf8)
        let choices = try JSONDecoder().decode(AlertPreferences.self, from: old)
        #expect(choices.notifications == [.fuel, .engine, .pressure])
        let encoded = try JSONEncoder().encode(choices)
        #expect(try JSONDecoder().decode(AlertPreferences.self, from: encoded) == choices)
        let limits = VehicleProfile.camry.alerts(choices, coldTirePSI: nil)
        #expect(limits.fuelPercent == 15)
        #expect(limits.pressureKPa == nil)
        #expect(limits.backgroundIntervals.isEmpty)
    }

    @Test func thresholdsRequireAProfileAndConfirmedPressure() throws {
        let generic = VehicleProfile.generic.alerts(enabled, coldTirePSI: 32)
        #expect(generic.notifications.contains(.engine))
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
        let monitor = AlertMonitor()
        let disabled = monitor.record(.fuel, value: 12, settings: AlertSettings())
        #expect(!disabled)
        let levels: [Double?] = [15, nil, 16, 14, 18, 14]
        let sent = levels.map { monitor.record(.fuel, value: $0, settings: settings) }
        #expect(sent == [true, false, false, false, false, true])
    }

    @Test func missingSensorsCannotClearLowPressure() {
        let monitor = AlertMonitor()
        let low = monitor.record(.pressure, value: 190, settings: settings, complete: false)
        #expect(low)
        _ = monitor.record(.pressure, value: 215, settings: settings, complete: false)
        #expect(monitor.active.contains(.pressure))
        _ = monitor.record(.pressure, value: 215, settings: settings)
        #expect(!monitor.active.contains(.pressure))
    }

    @Test func independentAlertsAndPermission() {
        let monitor = AlertMonitor()
        let denied = monitor.record(.engine, value: 1, settings: settings, authorized: false)
        #expect(!denied)
        let engine = monitor.record(.engine, value: 1, settings: settings)
        let coolant = monitor.record(.coolant, value: 110, settings: settings)
        #expect(engine && coolant)
        var choices = enabled
        choices[.fuel] = false
        let changed = VehicleProfile.camry.alerts(choices, coldTirePSI: 30)
        let repeated = monitor.record(.coolant, value: 111, settings: changed)
        #expect(!repeated)
        let sent = [1.0, 0, 1].map { monitor.record(.engine, value: $0, settings: changed) }
        #expect(sent == [false, false, true])
    }

    @Test func notificationsMigrateAndNeverGateTheIndicators() throws {
        let old = Data(
            #"{"lowFuel":true,"highCoolant":false,"lowPressure":true,"checkEngine":false}"#.utf8)
        var preferences = try JSONDecoder().decode(AlertPreferences.self, from: old)
        #expect(preferences.notifications == [.fuel, .pressure])
        preferences[.fuel] = false
        let muted = VehicleProfile.camry.alerts(preferences, coldTirePSI: nil)
        let monitor = AlertMonitor()
        #expect(!monitor.record(.fuel, value: 12, settings: muted))
        #expect(monitor.active == [.fuel])
        #expect(monitor.record(.fuel, value: 11, settings: settings))
        #expect(!monitor.record(.fuel, value: 11, settings: muted))
        #expect(!monitor.record(.fuel, value: 11, settings: settings))
        #expect(monitor.active == [.fuel])
        #expect(monitor.notified == [.fuel])
        #expect(!monitor.record(.abs, value: 1, settings: muted))
        #expect(monitor.active.contains(.abs))
        #expect(!monitor.record(.abs, value: nil, settings: muted))
        #expect(monitor.active.contains(.abs))
    }

    @Test func savedLightsKeepTheirOriginalKeysAndUnknownStates() throws {
        let original = Data(#"{"abs":true,"brake":false,"airbag":false}"#.utf8)
        var lights = try JSONDecoder().decode(WarningLights.self, from: original)
        #expect(lights[.abs] == true && lights[.brake] == false)
        #expect(lights[.oilPressure] == nil)
        lights[.oilPressure] = true
        let saved = try JSONEncoder().encode(lights)
        #expect(try JSONDecoder().decode(WarningLights.self, from: saved) == lights)
    }

    @Test func allManualIndicatorsCanBePreviewedWithoutSendingNotifications() {
        // Retain coverage of the 15 warnings in the US 2010 Camry manual.
        let manual: Set<VehicleAlert> = [
            .brake, .chargingSystem, .oilPressure, .engine, .airbag, .abs, .oilReminder,
            .tireWarning, .washerFluid, .doorOpen, .fuelLight, .driverBelt, .passengerBelt,
            .masterWarning, .smartKey,
        ]
        let session = VehicleSession(
            defaults: storage.defaults, source: .simulation, adapter: TestAdapter())
        defer { session.stop() }
        session.prepareSimulation()
        session.preferences.alerts.notifications = manual
        let simulated = session.featureSections.flatMap(\.rows).filter { $0.status == .simulated }
        #expect(manual.isSubset(of: session.sensorAlarms))
        #expect(Set(session.sensorAlarms.map(\.sign.name)).isSubset(of: simulated.map(\.name)))
        for lamp in session.sensorAlarms {
            if lamp == .engine {
                session.setSimulatedFault(true)
            } else {
                session.setSimulatedLight(lamp, enabled: true)
            }
            session.sampleSimulation(seconds: 1, at: .now)
            #expect(session.activeAlarms == [lamp])
            #expect(session.makeSnapshot(name: "Demo", at: .now)?.signs == [lamp.sign])
            if lamp == .engine {
                session.setSimulatedFault(false)
            } else {
                session.setSimulatedLight(lamp, enabled: false)
            }
        }
        session.setSimulatedLight(.fuelLight, enabled: true)
        session.simulateGeneratedAlarms(true)
        #expect(session.activeAlarms.contains(.fuel))
        #expect(session.activeWarnings.contains(.fuelLight))
        #expect(!session.activeWarnings.contains(.fuel))
        #expect(session.alertMonitor.notified.isEmpty)
    }

    @Test func chargingRequiresContinuousRunningSamplesOnOneSide() {
        let monitor = AlertMonitor()
        let start = Date.now
        func sample(_ seconds: Double, _ volts: Double?, rpm: Double? = 900) -> Double? {
            monitor.sustainedVoltage(
                volts, rpm: rpm, settings: settings,
                at: start.addingTimeInterval(seconds))
        }
        #expect(sample(0, 11, rpm: 0) == nil)
        #expect(sample(10, 11) == nil)
        #expect(sample(20, 11, rpm: nil) == nil)
        #expect(sample(30, 11) == nil)
        #expect(sample(40, 11) == nil)
        #expect(sample(50, 16) == nil)
        #expect(sample(70, 16) == nil)
        #expect(sample(80, 16) == nil)
        #expect(sample(90, 16) == nil)
        #expect(sample(100, 16) == 16)
        #expect(sample(101, 14) == 14)
        #expect(sample(102, 11) == nil)
        #expect(sample(103, nil) == nil)
        #expect(sample(104, 0) == nil)
        #expect(sample(105, .infinity) == nil)
    }

    @Test func onlyConfiguredLimitsAddPeriodicBackgroundReads() async throws {
        let choices = AlertPreferences(notifications: [.voltage, .oil, .transmission, .brake])
        let profile = VehicleProfile.camry
        let defaults = profile.alerts(choices, coldTirePSI: nil)
        #expect(defaults.backgroundIntervals == [.voltage: 8])
        #expect(VehicleAlert.oil.condition(150, settings: defaults) == false)
        let alarms = profile.alerts(
            choices, coldTirePSI: nil,
            limits: AlarmLimits(fuel: 20, coolant: 108, oil: 123, transmission: 120))
        #expect(alarms.backgroundIntervals == [.voltage: 8, .oil: 10])
        #expect(VehicleAlert.fuel.condition(19, settings: alarms) == true)
        #expect(VehicleAlert.coolant.condition(104, settings: alarms) == false)
        #expect(VehicleAlert.oil.condition(123, settings: alarms) == true)
        #expect(VehicleAlert.transmission.condition(120, settings: alarms) == true)
        let schedule = try #require(
            VehiclePolling(requests: .camry(features: [.stpx]), engineID: 0x7E8))
        var commands = [OBD.Request]()
        let reader = OBDReader { request in
            commands.append(request)
            return request == .camry(.fluid) ? "NO DATA" : "OK"
        }
        _ = try await schedule.next(reader, background: AlertSettings())
        #expect(commands.isEmpty)
        _ = try await schedule.next(reader, background: defaults)
        #expect(commands.contains(.camry(.warningLights)) && !commands.contains(.camry(.fluid)))
        _ = try await schedule.next(reader, background: alarms)
        #expect(commands.last == .camry(.fluid))
        #expect(!commands.contains(.camry(.selector)))
    }

    @Test func oilReminderUsesTheFirstDueSignalAndCalendarDays() throws {
        let due = Calendar.current.startOfDay(for: Date.now)
        let changed = try #require(Calendar.current.date(byAdding: .month, value: -1, to: due))
        let reminder = OilReminder(changed: changed, months: 1)
        let date = try #require(reminder.dueDate)
        for (days, stage): (Int, VehicleAlert?) in [
            (15, nil), (14, .serviceSoon), (0, .serviceDue),
        ] {
            let now = try #require(Calendar.current.date(byAdding: .day, value: -days, to: date))
            #expect(reminder.stage(at: now) == stage)
        }
        var counter = OilReminder(interval: VehicleProfile.camry.oilReminderMiles)
        for (miles, stage): (Int, VehicleAlert?) in [
            (4400, nil), (4500, .serviceSoon), (5000, .serviceDue), (0, nil),
        ] {
            counter.counterMiles = miles
            #expect(counter.stage(at: date) == stage)
        }
        counter.changed = changed
        counter.months = 1
        #expect(counter.stage(at: date) == .serviceDue)
    }

    @Test func displayBandsUseVehicleLimitsAndNeverCreateNotifications() {
        let session = VehicleSession(defaults: storage.defaults, source: .simulation)
        session.prepareSimulation()
        session.sampleSimulation(seconds: 12, at: .now)
        #expect(VehicleProfile.generic.tachometerRedZone == nil)
        let rpm = session.limits(for: .rpm)
        #expect(rpm.level(nil) == .normal)
        #expect(rpm.level(5999) == .normal)
        #expect(rpm.level(6000) == .caution)
        #expect(rpm.level(6300) == .critical)
        #expect(session.limits(for: .oil).level(115) == .normal)
        session.preferences.units = .us
        session.setLimits(AlarmLimits(fuel: 25, coolant: 110, oil: 115), for: .fuel)
        #expect(session.limits(for: .coolant).level(105) == .caution)
        #expect(session.limits(for: .oil).level(115) == .critical)
        session.readings[.fuel]?.record(28)
        session.readings[.estimatedRange]?.record(260)
        session.readings[.fuelRemaining]?.record(19.6)
        session.evaluateMeasurement(.fuel)
        #expect(!session.activeAlarms.contains(.fuel))
        #expect(session.readingLevel(.estimatedRange) == .caution)
        #expect(session.makeSnapshot(name: "Test", at: .now)?.fuelAttention == .caution)
        session.readings[.fuel]?.record(25)
        session.evaluateMeasurement(.fuel)
        session.readings[.fuel]?.record(26)
        session.evaluateMeasurement(.fuel)
        #expect(session.readingLevel(.fuelRemaining) == .critical)
        #expect(session.readingLevel(.estimatedRange) == .critical)
        #expect(session.readingLevel(.fillCost) == .normal)
        session.readings[.voltage]?.record(11)
        session.evaluateMeasurement(.voltage)
        #expect(session.readingLevel(.voltage) == .normal)
        #expect(session.alertMonitor.notified.isEmpty)
    }

    @Test func simulationShowsMutedWarningsInBothSurfacesAndNeverPosts() {
        let url = storage.snapshotURL
        let session = VehicleSession(
            defaults: storage.defaults, source: .simulation, snapshotURL: url)
        defer { session.stop() }
        session.activate()
        session.setSimulatedFault(true)
        session.simulateGeneratedAlarms(true)
        let expected: [VehicleAlert] = [.engine, .fuel, .pressure, .coolant, .serviceSoon]
        #expect(session.activeAlarms == expected)
        #expect(session.readingLevel(.coolant) == .critical)
        #expect(session.readingLevel(.tirePressure) == .critical)
        #expect(session.activeWarnings.warningLevel == .critical)
        session.preferences.alerts.notifications = Set(VehicleAlert.allCases)
        session.sampleSimulation(seconds: 2, at: .now)
        #expect(session.activeAlarms == expected)
        #expect(session.alertMonitor.notified.isEmpty)
        session.suspend()
        #expect(VehicleSnapshot.forWidget(from: url)?.signs == expected.map(\.sign))
        #expect(VehicleSnapshot.forWidget(from: url)?.fuelAttention == .critical)
        #expect(VehicleSnapshot.load(from: url) == nil)
    }
}
