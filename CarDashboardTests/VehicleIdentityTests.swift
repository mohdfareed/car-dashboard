import Foundation
import SwiftData
import Testing

@testable import CarDashboard

// Construct synthetic VINs with a zero serial. The same suffix must never imply a match.
enum TestECU {
    static let kentucky = "4T1BK3EK" + "3AU" + "000000"
    static let japan = "JTNBK3EK" + "6A3" + "000000"
    static let fourCylinder = "4T1BF3EK" + "8AU" + "000000"

    static func reply(_ payload: [UInt8], ecu: String = "7E8") -> String {
        func frame(_ bytes: [UInt8]) -> String {
            ecu + " " + bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        }
        let count = UInt8(payload.count)
        if count <= 7 { return frame([count] + payload) }
        var frames = [frame([0x10, count] + payload.prefix(6))]
        for index in stride(from: 6, to: payload.count, by: 7) {
            let packet = UInt8(0x21 + (index - 6) / 7)
            frames.append(frame([packet] + payload.dropFirst(index).prefix(7)))
        }
        return frames.joined(separator: "\r")
    }

    static func vin(_ value: String) -> String {
        reply([0x49, 0x02, 1] + value.utf8)
    }
}

@MainActor
struct VehicleIdentityTests {
    private let storage = TestStorage()

    // Stop the reader after its first live value. Supply further measurements with
    // explicit dates so a several-minute drive takes milliseconds to test.
    private func connect(_ session: VehicleSession, vin: String?) async throws {
        let reader = OBDReader { request in
            switch request {
            case .setup: return "OK"
            case .current(0): return "7E8 06 41 00 00 08 00 01"
            case .current(0x20): return "7E8 06 41 20 00 02 00 01"
            case .current(0x40): return "7E8 06 41 40 00 00 00 04"
            case .information(.supported): return "7E8 06 49 00 40 00 00 00"
            case .information(.vin): return vin.map(TestECU.vin) ?? "NO DATA"
            case .current(0x0D): return "7E8 03 41 0D 5A"
            case .codes: return "NO DATA"
            case .current(0x5E): throw ConnectionIssue.interrupted
            default: throw ConnectionIssue.adapter
            }
        }
        await #expect(throws: ConnectionIssue.interrupted) { try await session.poll(using: reader) }
        try #require(session.state == .live)
    }

    @Test func appSwitchesKeepTheSavedAdapterAndTheSameTrip() async throws {
        let defaults = storage.defaults
        let adapter = UUID()
        defaults.set(adapter.uuidString, forKey: "adapter")
        let session = VehicleSession(defaults: defaults)
        defer { session.stop() }
        try await connect(session, vin: TestECU.kentucky)
        let distance = try #require(session.readings[.tripDistance])
        let start = try #require(session.readings[.speed]?.updatedAt)
        session.suspend()
        #expect(session.state == .live)
        session.recordSensor(.speed, value: 90, at: start.addingTimeInterval(2))
        session.activate()
        #expect(session.readings[.tripDistance] === distance)
        #expect(abs((distance.value ?? 0) - 0.05) < 0.0001)
        #expect(session.identity.vin != nil)

        let idle = start.addingTimeInterval(3)
        session.recordSensor(.speed, value: 0, at: idle)
        session.recordSensor(.fuelRate, value: 1, at: idle)
        session.suspend()
        #expect(!session.shouldEndBackgroundTrip(at: idle))
        #expect(!session.shouldEndBackgroundTrip(at: idle.addingTimeInterval(60)))
        let parked = idle.addingTimeInterval(61)
        session.recordSensor(.fuelRate, value: 0, at: parked)
        #expect(!session.shouldEndBackgroundTrip(at: parked))
        #expect(session.shouldEndBackgroundTrip(at: parked.addingTimeInterval(30)))

        session.activate()
        session.suspend()
        #expect(session.state == .live)
        #expect(session.adapterID == adapter)
        #expect(session.readings[.tripDistance] === distance)
    }

    @Test func carHistorySurvivesReopeningWithoutCountingCheckpointsOrTripResetsTwice() async throws
    {
        // Reuse one scratch store. SwiftData can hold its SQLite files past the end of the test.
        let url = FileManager.default.temporaryDirectory.appending(
            path: "CarDashboardTests-History.store")
        func open(reset: Bool = false) throws -> VehicleSession {
            let config = ModelConfiguration(url: url, cloudKitDatabase: .none)
            let store = try ModelContainer(for: SavedVehicle.self, configurations: config)
            if reset {
                try store.mainContext.delete(model: SavedVehicle.self)
                try store.mainContext.save()
            }
            return VehicleSession(defaults: storage.defaults, historyStore: store)
        }
        let previousRange: Double
        do {
            let session = try open(reset: true)
            try await connect(session, vin: TestECU.kentucky)
            #expect(session.vehicle == .camry)
            let start = Date.now.addingTimeInterval(10)
            func drive(_ seconds: Int) {
                let time = start.addingTimeInterval(Double(seconds))
                session.recordSensor(.speed, value: 90, at: time)
                session.recordSensor(.fuelRate, value: 6, at: time)
                session.recordSensor(.fuel, value: 50, at: time)
            }
            for t in stride(from: 0, through: 600, by: 3) { drive(t) }
            let record = try #require(session.savedVehicle)
            session.preferences.alerts[.pressure] = true
            session.setTireTarget(.wheel(16), for: record)
            record.tireOrder = [3, 1, 4, 2]
            #expect(record.distance > 0)
            #expect(record.fuel > 0)
            session.resetTrip()
            for t in stride(from: 600, through: 900, by: 3) { drive(t) }
            previousRange = try #require(session.readings[.estimatedRange]?.value)
            session.suspend()
            #expect(session.identity.vin == nil)
            #expect(session.savedVehicle === record)
            #expect(session.viewingSaved)
            #expect(abs(record.distance - 22.5) < 0.0001)
            #expect(abs(record.fuel - 1.5) < 0.0001)
            #expect(!session.history.unavailable)
        }
        let reopened = try open()
        defer { reopened.stop() }
        #expect(reopened.readings[.estimatedRange]?.value == previousRange)
        try await connect(reopened, vin: TestECU.kentucky)
        #expect(reopened.history.vehicles.count == 1)
        let saved = try #require(reopened.savedVehicle)
        #expect(saved.suffix == "0000")
        #expect(saved.tireTarget == .wheel(16) && saved.targetPSI == 30)
        #expect(reopened.alerts.pressureKPa == 210)
        #expect(saved.tireOrder == [3, 1, 4, 2])
        #expect(abs(saved.distance - 22.5) < 0.0001)
        #expect(abs(saved.fuel - 1.5) < 0.0001)
        #expect(reopened.readings[.estimatedRange]?.value == nil)
        reopened.recordSensor(.fuel, value: 50)
        let range = try #require(reopened.readings[.estimatedRange]?.value)
        let newCar = try #require(RangeEstimate().kilometers(remaining: 35, vehicle: .camry))
        #expect(range > newCar)
        #expect(reopened.rangeBasis == .driving)
        reopened.forgetVehicle(saved)
        #expect(reopened.alerts.pressureKPa == nil)
        #expect(reopened.history.vehicles.isEmpty)
        #expect(reopened.rangeBasis == .rated)
        reopened.stop()
        #expect(try open().history.vehicles.isEmpty)
    }

    @Test func localStorageFailureStillAllowsLiveIdentificationAndRange() async throws {
        let session = VehicleSession(defaults: storage.defaults, historyStore: nil)
        defer { session.stop() }
        try await connect(session, vin: TestECU.kentucky)
        #expect(session.history.unavailable)
        #expect(session.savedVehicle == nil)
        #expect(session.vehicle == .camry)
        session.recordSensor(.fuel, value: 50)
        #expect(session.readings[.estimatedRange]?.value != nil)
    }

    @Test func matchingUsesTheWholeVINAndNeverSimulationOrAdapterIdentity() async throws {
        let url = storage.snapshotURL
        let store = try storage.makeHistoryStore()
        let session = VehicleSession(
            defaults: storage.defaults, snapshotURL: url, historyStore: store)
        defer { session.stop() }
        session.selectVehicle(.camry)
        try await connect(session, vin: TestECU.fourCylinder)
        #expect(session.vehicle == .generic)
        session.stop()
        try await connect(session, vin: TestECU.kentucky)
        let first = try #require(session.savedVehicle)
        session.preferences.alerts[.pressure] = true
        session.setTireTarget(.manual(32), for: first)
        #expect(session.alerts.pressureKPa != nil)
        session.selectVehicle(.generic)
        #expect(session.alerts.pressureKPa == nil)
        session.stop()
        try await connect(session, vin: TestECU.japan)
        let second = try #require(session.savedVehicle)
        #expect(session.alerts.pressureKPa == nil)
        session.setTireTarget(.manual(30), for: second)
        first.notifiedAlerts = ["engine", "pressure"]
        session.setTireTarget(.unset, for: first)
        #expect(first.notifiedAlerts == ["engine"])
        #expect(session.alerts.pressureKPa != nil)
        #expect(second.suffix == first.suffix)
        #expect(second.key != first.key)
        #expect(session.vehicle == .camry)
        session.recordSensor(.fuel, value: 50)
        session.recordSensor(.fuelRate, value: 6)
        session.recordSensor(.speed, value: 90, at: Date.now.addingTimeInterval(2))
        session.stop()
        #expect(second.distance > 0)
        let distance = second.distance
        session.select(.simulation)
        session.setTireTarget(.manual(32), for: second)
        #expect(second.coldTirePSI == 30)
        #expect(session.alerts.pressureKPa == nil)
        #expect(session.savedVehicle == nil)
        #expect(session.identity.vin == nil)
        session.sampleSimulation(seconds: 2, at: Date.now.addingTimeInterval(2))
        session.suspend()
        #expect(second.distance == distance)
        session.activate()
        #expect(session.savedVehicle === second && session.viewingSaved)
        try await connect(session, vin: nil)
        #expect(session.savedVehicle == nil)
        #expect(session.rangeBasis == .rated)
        #expect(VehicleSnapshot.load(from: url) == nil)
        session.stop()
        try await connect(session, vin: TestECU.kentucky)
        #expect(session.savedVehicle === first)
        #expect(session.vehicle == .generic)
        #expect(first.distance == 0)
        #expect(session.history.vehicles.count == 3)
        #expect(
            !session.diagnostics.summary(vehicle: .generic, source: .obd, units: .us).contains(
                TestECU.kentucky))
    }

    @Test func lastSeenCarSurvivesRelaunchSwitchingAndSimulation() throws {
        let url = storage.snapshotURL
        let store = try storage.makeHistoryStore()
        func open() -> VehicleSession {
            VehicleSession(
                defaults: storage.defaults, snapshotURL: url, historyStore: store,
                adapter: TestAdapter())
        }
        let session = open()
        let firstDate = Date.now.addingTimeInterval(-900)
        func connect(_ vin: String, fuel: Double, at date: Date) throws -> SavedVehicle {
            session.identify(VehicleIdentity(vin: VIN(vin)))
            session.configure(
                [.speed, .fuel], capabilities: VehicleCapabilities(metrics: [.speed, .fuel]))
            session.receive(.speed, value: 0, at: date)
            session.receive(.fuel, value: fuel, at: date)
            return try #require(session.savedVehicle)
        }
        let first = try connect(TestECU.kentucky, fuel: 18, at: firstDate)
        session.preferences.widgets = [.gauge(.fuel)]
        session.preferences.alerts[.fuel] = true
        session.stop()
        let second = try connect(TestECU.japan, fuel: 73, at: .now)
        #expect(session.preferences.widgets != [.gauge(.fuel)])
        #expect(!session.preferences.alerts[.fuel])
        session.selectSaved(first)
        #expect(session.savedVehicle === second)
        session.stop()
        session.selectSaved(first)
        #expect(session.lastSeen == firstDate)
        #expect(session.preferences.alerts[.fuel])
        session.setLimits(AlarmLimits(fuel: 20), for: .fuel)
        #expect(session.activeAlarms == [.fuel] && session.alertMonitor.notified.isEmpty)
        #expect(VehicleSnapshot.load(from: url)?.signs == [.fuel])
        session.select(.simulation)
        #expect(session.vehicle == .sample && session.savedVehicle == nil)
        session.preferences.widgets = [.gauge(.load)]
        session.preferences.pressureOverride = .bar
        session.suspend()
        #expect(session.savedVehicle === first && session.viewingSaved)
        #expect(session.preferences.widgets == [.gauge(.fuel)])
        let reopened = open()
        reopened.activate()
        #expect(reopened.state == .offline && reopened.adapter.scanning)
        #expect(reopened.savedVehicle === first && reopened.identity.vin == nil)
        #expect(reopened.readings[.fuel]?.value == 18)
        #expect(reopened.units.pressure == .bar && reopened.activeAlarms == [.fuel])
        #expect(reopened.status(for: Metric.fuel) == .saved)
        #expect(VehicleSnapshot.forWidget(from: url)?.fuelPercent == 18)
        reopened.selectSaved(second)
        #expect(reopened.readings[.fuel]?.value == 73)
        #expect(reopened.activeAlarms.isEmpty && reopened.alarmLimits.fuel == nil)
        #expect(VehicleSnapshot.forWidget(from: url)?.fuelPercent == 73)
        reopened.forgetVehicle(second)
        #expect(reopened.savedVehicle === first && reopened.lastSeen == firstDate)
        reopened.stop()
    }

    @Test func wheelSizeUpdatesOnlyTheSelectedCarAndPreservesManualTargets() throws {
        let store = try storage.makeHistoryStore()
        let session = VehicleSession(
            defaults: storage.defaults, historyStore: store, adapter: TestAdapter())
        defer { session.stop() }
        let vin = try #require(VIN(TestECU.kentucky))
        let other = try #require(VIN(TestECU.japan))
        let car = try #require(session.history.match(vin))
        let second = try #require(session.history.match(other))
        car.coldTirePSI = 30  // Last version saved only a pressure.
        car.lastTires = TireSample(
            date: .now, sensors: (1...4).map { .init(id: $0, kPa: 215, celsius: nil) })
        session.selectSaved(car)
        #expect(car.tireTarget == .manual(30) && car.wheelInches == nil)
        #expect(session.alerts.pressureKPa == 210)
        session.setTireTarget(.wheel(17), for: car)
        #expect(car.coldTirePSI == nil && car.targetPSI == 32)
        #expect(session.alerts.pressureKPa == 220)
        #expect(session.activeAlarms == [.pressure])
        session.preferences.pressureOverride = .psi
        #expect(session.limitDescription(.pressure) == "Below 32 psi when parked")
        session.preferences.pressureOverride = .kPa
        #expect(session.limitDescription(.pressure) == "Below 220 kPa when parked")
        session.setTireTarget(.wheel(18), for: car)
        #expect(car.tireTarget == .wheel(17))
        session.setTireTarget(.manual(30), for: car)
        #expect(session.activeAlarms.isEmpty && session.alerts.pressureKPa == 210)
        session.selectSaved(second)
        #expect(second.tireTarget == .unset && session.alerts.pressureKPa == nil)
        session.selectSaved(car)
        #expect(car.tireTarget == .manual(30))
        session.setTireTarget(.unset, for: car)
        #expect(session.alerts.pressureKPa == nil)
    }

    @Test func previousWidgetDataMigratesOnlyToItsOwner() throws {
        let defaults = storage.defaults
        let url = storage.snapshotURL
        let store = try storage.makeHistoryStore()
        let history = VehicleHistory(store: store, defaults: defaults)
        let firstVIN = try #require(VIN(TestECU.kentucky))
        let ownerVIN = try #require(VIN(TestECU.japan))
        let first = try #require(history.match(firstVIN))
        let owner = try #require(history.match(ownerVIN))
        let date = Date.now.addingTimeInterval(-600)
        let old = VehicleSnapshot(
            date: date, name: "Example", fuelPercent: 35, distanceUnit: "mi",
            trip: .init(rangeKilometers: 179, distanceKilometers: 20, litersUsed: 3))
        try old.save(to: url)
        defaults.set(owner.key, forKey: "snapshotVehicle")
        let session = VehicleSession(
            defaults: defaults, snapshotURL: url, historyStore: store, adapter: TestAdapter())
        #expect(session.savedVehicle === owner && session.lastSeen == date)
        #expect(session.readings[.estimatedRange]?.value == 179)
        session.selectSaved(first)
        #expect(session.readings.isEmpty && VehicleSnapshot.load(from: url) == nil)
        session.selectSaved(owner)
        #expect(session.readings[.fuel]?.value == 35)
        #expect(session.readings[.estimatedRange]?.value == 179)
        #expect(VehicleSnapshot.load(from: url)?.date == date)
    }

    @Test func capabilitiesAndOfflineValuesDoNotRequireAnOBDReader() throws {
        let store = try storage.makeHistoryStore()
        let adapter = TestAdapter()
        let session = VehicleSession(
            defaults: storage.defaults, historyStore: store, adapter: adapter)
        defer { session.stop() }
        let inputs = VehicleCapabilities(
            metrics: [.gear, .fuel, .speed, .oil], sensorAlarms: [.airbag, .doorOpen])
        let info = VehicleIdentity(vin: VIN(TestECU.fourCylinder))
        session.identify(info)
        session.configure([.speed, .fuel, .oil], capabilities: inputs)
        let date = Date.now.addingTimeInterval(-200)
        session.receive(.speed, value: 0, at: date)
        session.receive(.fuel, value: 40, at: date)
        session.receive(.oil, value: nil)
        session.receive(.rpm, value: 800)
        session.recordGear(.park)
        session.recordLights([.doorOpen: true])
        session.recordLights([.airbag: false])
        #expect(session.sensorState(.doorOpen) == nil)
        #expect(session.activeAlarms == [.doorOpen])
        #expect(session.vehicle == .generic && session.vehiclePolling == nil)
        #expect(session.status(for: VehicleAlert.airbag) == .received)
        #expect(session.status(for: VehicleAlert.abs) == .unavailable)
        #expect(session.status(for: Metric.oil) == .noReply)
        #expect(session.status(for: Metric.rpm) == .unavailable)
        #expect(!session.offers(.estimatedRange))
        session.stop()
        #expect(session.gear == .park)
        session.identify(info)
        session.configure([.speed, .fuel, .oil], capabilities: inputs)
        session.receive(.speed, value: 0)
        #expect(session.gear == nil && session.readings[.fuel]?.value == nil)
        session.stop()
        #expect(session.readings[.fuel]?.value == 40)
        #expect(session.readings[.fuel]?.updatedAt == date)
        #expect(session.status(for: VehicleAlert.airbag) == .saved)
        #expect(session.sensorAlarms == [.airbag, .doorOpen])
        #expect(session.sensorState(.doorOpen) == true && session.sensorState(.airbag) == false)
        #expect(session.activeAlarms == [.doorOpen])
        session.identify(VehicleIdentity())
        session.configure([.speed], capabilities: inputs)
        session.receive(.speed, value: 20)
        #expect(session.savedVehicle == nil && session.gear == nil)
        session.stop()
        #expect(session.readings[.speed]?.value == 0 && adapter.scans.isEmpty)
    }

    @Test func onlySupportedCamrysMatch() {
        #expect(VIN(TestECU.kentucky)?.vehicle == .camry)
        #expect(VIN(TestECU.japan)?.vehicle == .camry)
        #expect(VIN("4T1BK3EK" + "XAU" + "000009")?.vehicle == .camry)
        #expect(VIN(TestECU.fourCylinder) != nil)
        #expect(VIN(TestECU.fourCylinder)?.vehicle == nil)
        #expect(VIN("4T1BK3EK" + "1BU" + "000000")?.vehicle == nil)
        #expect(VIN("4T1BK3EK" + "2AR" + "000000")?.vehicle == nil)
        #expect(VIN("4T1BK3EK" + "4AU" + "000000") == nil)
        #expect(VIN(String(repeating: "0", count: 17)) == nil)
        #expect(VIN(String(TestECU.kentucky.dropLast())) == nil)
        for letter in ["I", "O", "Q", " ", "é"] {
            #expect(VIN(letter + TestECU.kentucky.dropFirst()) == nil)
        }
    }

    @Test func identificationReadsOnlyAdvertisedRecordsFromTheEngine() async throws {
        var sent: [String] = []
        let reader = OBDReader { request in
            sent.append(request.text)
            switch request.text {
            case "0900": return "7E8 06 49 00 54 40 00 00"
            case "0902":
                let other = TestECU.reply([0x49, 2, 1] + TestECU.fourCylinder.utf8, ecu: "7E9")
                return TestECU.vin(TestECU.kentucky) + "\r" + other
            case "0904":
                return TestECU.reply([0x49, 4, 2] + "ENGINE-A        ENGINE-B        ".utf8)
            case "0906": return TestECU.reply([0x49, 6, 2, 0, 1, 2, 3, 0xAB, 0xCD, 4, 5])
            case "090A": return TestECU.reply([0x49, 10, 1] + "ECM-Engine          ".utf8)
            default: throw ConnectionIssue.adapter
            }
        }
        let identity = try await reader.identify()
        #expect(identity.vin == VIN(TestECU.kentucky))
        #expect(identity.calibrations == ["ENGINE-A", "ENGINE-B"])
        #expect(identity.verificationNumbers == ["00010203", "ABCD0405"])
        #expect(identity.computer == "ECM-Engine")
        #expect(sent == ["0900", "0902", "0904", "0906", "090A"])
    }

    @Test func malformedOrMissingInfoNeverSuppliesIdentity() async throws {
        let responses = [
            "NO DATA", "7E8 03 7F 09 12",
            TestECU.reply([0x49, 2, 1] + TestECU.kentucky.utf8, ecu: "7E9"),
            TestECU.reply([0x49, 2, 2] + TestECU.kentucky.utf8),
            TestECU.reply([0x49, 4, 1] + TestECU.kentucky.utf8),
            String(TestECU.vin(TestECU.kentucky).dropLast(5)),
        ]
        for reply in responses {
            let reader = OBDReader { request in
                switch request {
                case .information(.supported): return "7E8 06 49 00 40 00 00 00"
                case .information(.vin): return reply
                default: throw ConnectionIssue.adapter
                }
            }
            let info = try await reader.identify()
            #expect(info.vin == nil)
            #expect(info.calibrations.isEmpty)
        }
    }

    @Test func oilRemindersFollowOneVerifiedCarAndRequireAnExplicitCounterChoice() async throws {
        let store = try storage.makeHistoryStore()
        let adapter = TestAdapter()
        adapter.features = [.stpx]
        let session = VehicleSession(
            defaults: storage.defaults, historyStore: store, adapter: adapter)
        defer { session.stop() }
        try await connect(session, vin: TestECU.kentucky)
        let first = try #require(session.savedVehicle)
        let today = Date.now
        session.record(.lights([.abs: true, .brake: false, .slip: false]))
        session.record(.lights(nil))
        #expect(session.sensorState(.abs) == nil)
        #expect(session.activeAlarms == [.abs])
        session.record(.lights([.abs: false, .brake: false, .slip: false]))
        #expect(session.activeAlarms.isEmpty)
        session.useOilCounter(true, for: first)
        #expect(first.usesOilCounter != true)
        session.serviceCounterMiles = 5000
        session.evaluateService()
        #expect(session.activeAlarms.isEmpty)
        session.useOilCounter(true, for: first)
        #expect(session.activeAlarms == [.serviceDue])
        session.markOilChanged(for: first, months: 6, at: today)
        #expect(first.oilChangedAt == today && first.oilIntervalMonths == 6)
        #expect(session.activeAlarms == [.serviceDue])
        session.serviceCounterMiles = 0
        session.evaluateService()
        #expect(session.activeAlarms.isEmpty)
        #expect(first.oilChangedAt == today)
        session.stop()
        try await connect(session, vin: TestECU.japan)
        #expect(session.oilReminder.dueDate == nil)
        session.removeOilReminder(for: first)
        session.markOilChanged(for: first, months: 1)
        #expect(first.oilIntervalMonths == 6)
        session.select(.simulation)
        session.simulateGeneratedAlarms(true)
        session.markOilChanged(for: nil, months: 6)
        #expect(!session.activeAlarms.contains(.serviceSoon))
        #expect(first.oilChangedAt == today)
        session.suspend()
        session.activate()
        #expect(session.savedVehicle !== first && session.viewingSaved)
        try await connect(session, vin: TestECU.kentucky)
        #expect(session.oilReminder.changed == today)
        #expect(session.oilReminder.counterMiles == nil)
        session.removeOilReminder(for: first)
        #expect(first.oilChangedAt == nil && first.usesOilCounter == true)
        session.selectVehicle(.generic)
        #expect(!session.canUseServiceCounter)
    }
}
