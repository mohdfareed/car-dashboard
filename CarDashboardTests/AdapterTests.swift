import Foundation
import Testing

@testable import CarDashboard

@MainActor
@Observable
final class TestAdapter: OBDAdapter {
    let name = "Test adapter"
    let savedDeviceKey = "adapter"
    let pairingInstructions = "Synthetic"
    var features: Set<AdapterFeature> = []
    var devices: [AdapterDevice] = []
    var scanning = false
    var scans: [UUID?] = []
    var onEvent: ((AdapterEvent) -> Void)?
    weak var recorder: SessionRecorder?

    func recordStatus() {}
    func scan(preferred: UUID?) {
        scans.append(preferred)
        scanning = true
    }
    func connect(_ device: AdapterDevice) {
        scanning = false
        onEvent?(.connecting)
        onEvent?(.ready(device.id))
    }
    func close() { scanning = false }
    func exchange(_ request: OBD.Request) async throws -> String {
        throw ConnectionIssue.interrupted
    }
}

@MainActor
struct AdapterTests {
    @Test func ignitionLossOnlyRetriesOnceUntilTheNextSession() {
        let adapter = TestAdapter()
        let session = VehicleSession(adapter: adapter)
        defer { session.stop() }
        adapter.onEvent?(.failed(.noReply))
        #expect(session.retryScheduled)
        #expect(!session.canRetryConnection)
        adapter.onEvent?(.failed(.ignition))
        #expect(!session.retryScheduled)
        #expect(session.canRetryConnection)
        session.scanForAdapters()
        adapter.onEvent?(.failed(.timeout))
        #expect(session.retryScheduled)
        session.suspend()
        #expect(!session.retryScheduled)
    }

    @Test func repeatedLinkLossWhileParkedOnlyRequestsOneReconnect() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let id = UUID()
        defaults.set(id.uuidString, forKey: "adapter")
        let adapter = TestAdapter()
        adapter.features = [.backgroundConnection]
        let session = VehicleSession(defaults: defaults, adapter: adapter)
        defer {
            session.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        session.suspend()
        adapter.onEvent?(.failed(.interrupted))
        #expect(adapter.scans == [id])
        adapter.onEvent?(.failed(.interrupted))
        #expect(adapter.scans == [id])
        #expect(session.issue == .interrupted)
        #expect(!session.retryScheduled)
    }

    @Test func backgroundRestorationOnlyAcceptsTheSavedDevice() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let id = UUID()
        let adapter = TestAdapter()
        defaults.set(id.uuidString, forKey: adapter.savedDeviceKey)
        let session = VehicleSession(defaults: defaults, adapter: adapter)
        defer {
            session.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        session.restoreConnection()
        #expect(adapter.scans.isEmpty)
        adapter.features = [.backgroundConnection]
        session.restoreConnection()
        #expect(adapter.scans == [id])
        adapter.onEvent?(.connecting)
        adapter.onEvent?(.ready(UUID()))
        #expect(session.state == .offline)
        #expect(session.adapterID == id)
        #expect(defaults.string(forKey: adapter.savedDeviceKey) == id.uuidString)
    }

    @Test func profileAndAdapterMustBothSupportEachRead() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let adapter = TestAdapter()
        let session = VehicleSession(defaults: defaults, adapter: adapter)
        defer {
            session.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        session.restoreConnection()
        #expect(adapter.scans.isEmpty)
        session.selectVehicle(.camry)
        #expect(session.offers(.speed))
        #expect(!session.offers(.gear))
        #expect(!session.offersWarningLights)
        adapter.features = [.stpx]
        #expect(session.offers(.gear))
        #expect(session.offersWarningLights)
        #expect(!session.offers(.tirePressure))
        adapter.features.insert(.stnKLine)
        #expect(session.offers(.tirePressure))
        #expect(!session.canReadTires)
        #expect(session.supported.isEmpty)
        session.selectVehicle(.generic)
        #expect(!session.offers(.tirePressure))
        #expect(!session.offers(.gear))
        #expect(!session.offersWarningLights)
    }
}
