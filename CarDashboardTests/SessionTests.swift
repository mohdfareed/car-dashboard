import Foundation
import SwiftUI
import Testing

@testable import CarDashboard

@MainActor
struct SessionTests {
    private let storage = TestStorage()

    @Test func simulatedDrivesCoverAllSensors() {
        let session = VehicleSession(defaults: storage.defaults, source: .simulation)
        session.prepareSimulation()
        for drive in Drive.allCases {
            session.preferences.drive = drive
            session.sampleSimulation(seconds: 0, at: .now)
            for metric in Metric.sensors {
                #expect(session.status(for: metric) == .simulated, "\(drive) · \(metric)")
            }
            let first = drive.readings(seconds: 0)
            #expect(first[.rpm] != drive.readings(seconds: 25)[.rpm])
            #expect(first.values.allSatisfy { $0.isFinite })
        }
        #expect(Drive.idle.readings(seconds: 10)[.speed] == 0)
        #expect(Drive.diagnostics(fault: true).codes[.stored] == ["P0455"])
        #expect(Drive.diagnostics(fault: false).codeCount == 0)
    }

    @Test func sourceChangesClearSimulatedReadings() {
        let session = VehicleSession(defaults: storage.defaults, source: .simulation)
        session.activate()
        session.setSimulatedFault(true)
        #expect(session.readings[.speed]?.value != nil)
        #expect(session.diagnostics.readiness?.checkEngine == true)
        session.select(.obd)
        #expect(session.state == .offline)
        #expect(session.readings.isEmpty)
        #expect(session.diagnostics.codeCount == nil)
        #expect(!session.adapter.scanning)
        #expect(session.supported.isEmpty)
    }

    @Test func groupedTilesPreserveTheFirstPositionAndAllIndividualReadings() {
        let defaults = storage.defaults
        var saved = Preferences()
        saved.color = .mint
        saved.widgets = [
            .calculation(.tripCost), .gauge(.speed), .gauge(.oxygen2),
            .calculation(.tripDistance), .gauge(.oxygen1),
        ]
        saved.save(to: defaults)
        var migrated = Preferences.load(from: defaults)
        #expect(migrated.color == .mint)
        #expect(
            migrated.widgets == [
                .pair(.tripDistance, .tripCost), .gauge(.speed), .pair(.oxygen1, .oxygen2),
            ])
        migrated.toggle(.tripCost)
        #expect(!migrated.widgets.contains(DashboardWidget(.tripDistance)))
        migrated.toggle(.tripDistance)
        #expect(migrated.widgets.last == DashboardWidget(.tripCost))
        let metrics = DashboardWidget.catalog.flatMap(\.metrics)
        #expect(Set(metrics) == Set(Metric.allCases))
        #expect(metrics.count == Metric.allCases.count)
        for tile in DashboardWidget.catalog {
            #expect(DashboardWidget(rawValue: tile.rawValue) == tile)
            for metric in tile.metrics { #expect(DashboardWidget(metric) == tile) }
        }
    }

    @Test func settingsRoundTrip() {
        let defaults = storage.defaults
        let session = VehicleSession(defaults: defaults)
        session.preferences.widgets = [.gauge(.load)]
        session.preferences.toggle(.load)
        #expect(session.preferences.widgets == [.gauge(.load)])
        session.preferences.toggle(.rpm)
        session.preferences.toggle(.speed)
        session.preferences.widgets.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        session.preferences.appearance = .dark
        session.preferences.units = .us
        session.preferences.temperatureOverride = .celsius
        session.preferences.distanceOverride = .kilometers
        session.preferences.pressureOverride = .bar
        let restored = Preferences.load(from: defaults)
        #expect(restored.widgets == [.gauge(.speed), .gauge(.load), .gauge(.rpm)])
        #expect(restored.appearance == .dark)
        #expect(restored.units == .us)
        #expect(restored.temperatureOverride == .celsius)
        #expect(restored.distanceOverride == .kilometers)
        #expect(restored.displayUnits().pressure == .bar)
        #expect(restored.displayUnits() == session.units)
    }

    @Test func liveSessionReadsUntilEngineStopsReplying() async throws {
        let session = VehicleSession(defaults: storage.defaults, source: .obd)
        session.showingDiagnostics = true
        defer { session.stop() }
        var speedRequests = 0
        let reader = OBDReader { request in
            switch request {
            case .setup: return "OK"
            case .information(.supported): return "NO DATA"
            case .current(0): return "7E8 06 41 00 A0 08 00 00"
            case .current(0x0D):
                speedRequests += 1
                if speedRequests == 4 {
                    #expect(session.state == .live)
                    #expect(session.readings[.speed]?.value == 42)
                    #expect(session.readings[.rpm] == nil)
                    #expect(session.additional.first?.value == "Closed loop")
                    #expect(session.diagnostics.codes[.stored] == ["P0420"])
                    session.showingDiagnostics = false
                    #expect(session.additional.first?.value == nil)
                }
                return speedRequests <= 3 ? "7E8 03 41 0D 2A" : "NO DATA"
            case .current(1): return "7E8 06 41 01 81 07 00 00"
            case .current(3):
                #expect(session.showingDiagnostics)
                return "7E8 04 41 03 02 00"
            case .codes(.stored): return "7E8 04 43 01 04 20"
            case .codes: return "NO DATA"
            default: throw ConnectionIssue.adapter
            }
        }
        await #expect(throws: ConnectionIssue.noReply) { try await session.poll(using: reader) }
        #expect(speedRequests > 4)
        #expect(session.readings[.speed]?.value == nil)
    }

    @Test func sampleHistoryIsBounded() {
        let reading = Reading()
        let start = Date.now
        for i in 0...180 {
            reading.record(Double(i), at: start.addingTimeInterval(Double(i)))
        }
        #expect(reading.history.count == 61)
        #expect(reading.value == 180)
        reading.expire(before: start.addingTimeInterval(179))
        #expect(reading.value == 180)
        reading.expire(before: start.addingTimeInterval(181))
        #expect(reading.value == nil)
        reading.record(1)
        reading.record(nil)
        #expect(reading.value == nil)
    }
}

extension SessionTests {
    @Test func connectionIsRememberedButSimulationIsTemporary() {
        let defaults = storage.defaults
        let adapter = TestAdapter()
        let session = VehicleSession(defaults: defaults, adapter: adapter)
        let id = UUID()
        #expect(session.source == .obd)
        adapter.onEvent?(.connecting)
        adapter.onEvent?(.ready(id))
        session.suspend()
        #expect(VehicleSession(defaults: defaults).adapterID == id)
        session.select(.simulation)
        session.setSimulatedFault(true)
        session.suspend()
        #expect(session.state == .offline)
        #expect(session.source == .obd)
        #expect(!session.simulatedFault)
        #expect(session.readings.isEmpty)
        #expect(session.adapterID == id)
        session.forgetAdapter()
        #expect(VehicleSession(defaults: defaults).adapterID == nil)
        session.stop()
    }

    @Test func homeScreenPreviewIsSeparateFromRealReadings() throws {
        let url = storage.snapshotURL
        let session = VehicleSession(
            defaults: storage.defaults, source: .simulation, snapshotURL: url)
        defer { session.stop() }
        session.activate()
        session.setSimulatedFault(true)
        session.setSimulatedWarnings(true)
        session.preferences.units = .us
        session.preferences.fuelPrice = 3.785411784
        let fuel = try #require(session.readings[.fuel]?.value)
        let cost = try #require(session.readings[.fillCost]?.value)
        #expect(cost > 0)
        #expect(VehicleSnapshot.forWidget(from: url)?.fillCost == Metric.fillCost.format(cost, .us))
        let warnings = session.activeWarnings
        #expect(warnings.contains(.engine))
        session.suspend()
        #expect(session.source == .obd)
        #expect(VehicleSnapshot.load(from: url) == nil)
        let entries = VehicleSnapshot.widgetTimeline(from: url)
        let preview = try #require(entries.first?.snapshot)
        #expect(preview.name == "Simulation")
        #expect(preview.fuelPercent == fuel)
        #expect(preview.fillCost == Metric.fillCost.format(cost, .us))
        #expect(preview.signs == warnings)
        #expect(entries.count == 2)
        #expect(entries.last?.date == preview.date.addingTimeInterval(300))
        #expect(entries.last?.snapshot == nil)
        session.activate()
        #expect(VehicleSnapshot.forWidget(from: url) == nil)
        session.select(.simulation)
        session.select(.obd)
        #expect(VehicleSnapshot.forWidget(from: url) == nil)
    }

    @Test func simulationTemporarilyOverlaysTheRealSummaryWithoutReplacingIt() async throws {
        let url = storage.snapshotURL
        let session = VehicleSession(defaults: storage.defaults, snapshotURL: url)
        defer { session.stop() }
        session.selectVehicle(.camry)
        session.preferences.units = .us
        session.select(.simulation)
        session.suspend()
        #expect(VehicleSnapshot.load(from: url) == nil)
        // Return to the foreground before the first diagnostics scan.
        session.activate()
        #expect(VehicleSnapshot.forWidget(from: url) == nil)
        var count = 0
        let reader = OBDReader { request in
            switch request {
            case .setup: return "OK"
            case .information(.supported): return "NO DATA"
            case .current(0): return "7E8 06 41 00 80 08 00 00"
            case .current(0x0D):
                count += 1
                if count > 1 { throw ConnectionIssue.interrupted }
                return "7E8 03 41 0D 2A"
            case .current(1): return "7E8 06 41 01 81 07 00 00"
            case .codes: return "NO DATA"
            default: throw ConnectionIssue.adapter
            }
        }
        await #expect(throws: ConnectionIssue.interrupted) { try await session.poll(using: reader) }
        session.suspend()
        let snapshot = try #require(VehicleSnapshot.load(from: url))
        #expect(snapshot.name == "Toyota Camry")
        #expect(snapshot.signs == [.engine])
        #expect(snapshot.distanceUnit == "mi")
        #expect(snapshot.range == nil)
        #expect(snapshot.fuelPercent == nil)
        session.select(.simulation)
        session.suspend()
        #expect(VehicleSnapshot.load(from: url) == snapshot)
        let entries = VehicleSnapshot.widgetTimeline(from: url)
        let preview = try #require(entries.first?.snapshot)
        #expect(preview.name == "Simulation")
        #expect(entries.last?.snapshot == snapshot)
        let later = preview.date.addingTimeInterval(300)
        let restored = VehicleSnapshot.widgetTimeline(from: url, at: later)
        #expect(restored.count == 1)
        #expect(restored.first?.snapshot == snapshot)
        session.forgetAdapter()
        #expect(VehicleSnapshot.forWidget(from: url) == nil)
    }

    @Test func widgetAppearanceBeforeFirstDrive() {
        let url = storage.snapshotURL
        let session = VehicleSession(defaults: storage.defaults, snapshotURL: url)
        session.preferences.color = .mint
        session.preferences.appearance = .dark
        let expected = DashboardAppearance(theme: .dark, color: .mint)
        #expect(DashboardAppearance.load(beside: url) == expected)
        #expect(VehicleSnapshot.load(from: url) == nil)
        session.preferences.appearance = .system
        session.preferences.color = .blue
        #expect(DashboardAppearance.load(beside: url) == DashboardAppearance())
    }

    @Test func tireSummaryUsesOnlyAssignedWheelNames() {
        let mapped = Drive.tires(at: .now)
        var numbered = mapped
        numbered.order = nil
        #expect(numbered.summary(.kPa).contains("Sensor 1"))
        #expect(mapped.summary(.psi).contains("Front left"))
        #expect(numbered.wheels == nil)
    }
}
