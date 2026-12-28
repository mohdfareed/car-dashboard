import Foundation
import SwiftData
import SwiftUI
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

    @Test func appSwitchesKeepTheSavedAdapterAndTheSameTripUntilOptOut() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let adapter = UUID()
        defaults.set(adapter.uuidString, forKey: "adapter")
        let session = VehicleSession(defaults: defaults)
        defer {
            session.stop()
            defaults.removePersistentDomain(forName: suite)
        }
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
        session.preferences.connectInBackground = false
        session.suspend()
        #expect(session.state == .offline)
        #expect(session.adapterID == adapter)
        #expect(session.readings.isEmpty)
    }

    @Test func carHistorySurvivesReopeningWithoutCountingCheckpointsOrTripResetsTwice() async throws
    {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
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
            return VehicleSession(defaults: defaults, historyStore: store)
        }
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
            session.setColdTirePSI(30, for: record)
            record.tireOrder = [3, 1, 4, 2]
            #expect(record.distance > 0)
            #expect(record.fuel > 0)
            session.resetTrip()
            for t in stride(from: 600, through: 900, by: 3) { drive(t) }
            session.suspend()
            #expect(session.identity.vin == nil)
            #expect(session.savedVehicle == nil)
            #expect(abs(record.distance - 22.5) < 0.0001)
            #expect(abs(record.fuel - 1.5) < 0.0001)
            #expect(!session.history.unavailable)
        }
        let reopened = try open()
        defer { reopened.stop() }
        try await connect(reopened, vin: TestECU.kentucky)
        #expect(reopened.history.vehicles.count == 1)
        let saved = try #require(reopened.savedVehicle)
        #expect(saved.suffix == "0000")
        #expect(saved.coldTirePSI == 30)
        #expect(reopened.alerts.pressureKPa != nil)
        #expect(saved.tireOrder == [3, 1, 4, 2])
        #expect(abs(saved.distance - 22.5) < 0.0001)
        #expect(abs(saved.fuel - 1.5) < 0.0001)
        #expect(reopened.readings[.estimatedRange]?.value == nil)
        reopened.recordSensor(.fuel, value: 50)
        let range = try #require(reopened.readings[.estimatedRange]?.value)
        let rated = try #require(Vehicle.camry.ratedKmPerLiter)
        #expect(abs(range - 35 * (22.5 + rated) / 2.5) < 0.0001)
        #expect(reopened.rangeBasis == .driving)
        let details = VehicleInformationView()
            .environment(reopened)
            .environment(\.horizontalSizeClass, .compact)
        try SessionTests.capture(
            details, name: "VehicleHistory", size: CGSize(width: 350, height: 700))
        try SessionTests.capture(
            AlertsView().environment(reopened), name: "VehicleAlerts",
            size: CGSize(width: 350, height: 700))
        reopened.forgetVehicle(saved)
        #expect(reopened.alerts.pressureKPa == nil)
        #expect(reopened.history.vehicles.isEmpty)
        #expect(reopened.rangeBasis == .rated)
        reopened.stop()
        #expect(try open().history.vehicles.isEmpty)
    }

    @Test func localStorageFailureStillAllowsLiveIdentificationAndRange() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let session = VehicleSession(defaults: defaults, historyStore: nil)
        defer {
            session.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        try await connect(session, vin: TestECU.kentucky)
        #expect(session.history.unavailable)
        #expect(session.savedVehicle == nil)
        #expect(session.vehicle == .camry)
        session.recordSensor(.fuel, value: 50)
        #expect(session.readings[.estimatedRange]?.value != nil)
    }

    @Test func matchingUsesTheWholeVINAndNeverSimulationOrAdapterIdentity() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let url = FileManager.default.temporaryDirectory.appending(path: suite)
        let store = try ModelContainer(
            for: SavedVehicle.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let session = VehicleSession(defaults: defaults, snapshotURL: url, historyStore: store)
        defer {
            session.stop()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: url)
        }
        session.selectVehicle(.camry)
        try await connect(session, vin: TestECU.fourCylinder)
        #expect(session.vehicle == .generic)
        session.stop()
        try await connect(session, vin: TestECU.kentucky)
        let first = try #require(session.savedVehicle)
        session.preferences.alerts[.pressure] = true
        session.setColdTirePSI(32, for: first)
        #expect(session.alerts.pressureKPa != nil)
        session.selectVehicle(.generic)
        #expect(session.alerts.pressureKPa == nil)
        session.stop()
        try await connect(session, vin: TestECU.japan)
        let second = try #require(session.savedVehicle)
        #expect(session.alerts.pressureKPa == nil)
        session.setColdTirePSI(30, for: second)
        first.notifiedAlerts = ["engine", "pressure"]
        session.setColdTirePSI(nil, for: first)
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
        session.setColdTirePSI(32, for: second)
        #expect(second.coldTirePSI == 30)
        #expect(session.alerts.pressureKPa == nil)
        #expect(session.savedVehicle == nil)
        #expect(session.identity.vin == nil)
        session.sampleSimulation(seconds: 2, at: Date.now.addingTimeInterval(2))
        session.suspend()
        #expect(second.distance == distance)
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
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let store = try ModelContainer(
            for: SavedVehicle.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let adapter = TestAdapter()
        adapter.features = [.stpx]
        let session = VehicleSession(defaults: defaults, historyStore: store, adapter: adapter)
        defer {
            session.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        try await connect(session, vin: TestECU.kentucky)
        let first = try #require(session.savedVehicle)
        let today = Date.now
        session.record(.lights(WarningLights(abs: true, brake: false, slip: false)))
        session.record(.lights(nil))
        #expect(session.sensorState(.abs) == nil)
        #expect(session.activeAlarms == [.abs])
        session.record(.lights(WarningLights(abs: false, brake: false, slip: false)))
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
        try await connect(session, vin: TestECU.kentucky)
        #expect(session.oilReminder.changed == today)
        #expect(session.oilReminder.counterMiles == nil)
        session.removeOilReminder(for: first)
        #expect(first.oilChangedAt == nil && first.usesOilCounter == true)
        session.selectVehicle(.generic)
        #expect(!session.canUseServiceCounter)
    }
}
