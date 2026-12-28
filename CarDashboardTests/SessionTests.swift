import Foundation
import SwiftUI
import Testing
import UIKit

@testable import CarDashboard

@MainActor
struct SessionTests {
    @Test func simulatedDrivesCoverAllSensors() {
        for drive in Drive.allCases {
            let first = drive.readings(seconds: 0)
            let later = drive.readings(seconds: 25)
            // The session derives tank level from actual simulated fuel consumption.
            #expect(Set(first.keys).union([.fuel]) == Set(Metric.sensors))
            #expect(first[.rpm] != later[.rpm])
            #expect(first.values.allSatisfy { $0.isFinite })
        }
        #expect(Drive.idle.readings(seconds: 10)[.speed] == 0)
        #expect(Drive.diagnostics(fault: true).codes[.stored] == ["P0455"])
        #expect(Drive.diagnostics(fault: false).codeCount == 0)
    }

    @Test func sourceChangesClearSimulatedReadings() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = VehicleSession(defaults: defaults, source: .simulation)
        session.activate()
        session.setSimulatedFault(true)
        try await Task.sleep(for: .milliseconds(100))
        #expect(session.readings[.speed]?.value != nil)
        #expect(session.diagnostics.readiness?.checkEngine == true)
        session.select(.obd)
        #expect(session.state == .offline)
        #expect(session.readings.isEmpty)
        #expect(session.diagnostics.codeCount == nil)
        #expect(!session.adapter.scanning)
        #expect(session.supported.isEmpty)
    }

    @Test func groupedTilesPreserveTheFirstPositionAndAllIndividualReadings() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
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

    @Test func settingsRoundTrip() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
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
        #expect(session.preferences.connectInBackground)
        session.preferences.connectInBackground = false
        let restored = Preferences.load(from: defaults)
        #expect(restored.widgets == [.gauge(.speed), .gauge(.load), .gauge(.rpm)])
        #expect(restored.appearance == .dark)
        #expect(restored.units == .us)
        #expect(restored.temperatureOverride == .celsius)
        #expect(restored.distanceOverride == .kilometers)
        #expect(!restored.connectInBackground)
        #expect(restored.displayUnits() == session.units)
    }

    @Test func liveSessionReadsUntilEngineStopsReplying() async throws {
        let session = VehicleSession(source: .obd)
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
        #expect(speedRequests == 9)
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

    @Test func metricSymbolsExist() {
        for metric in Metric.allCases {
            #expect(UIImage(systemName: metric.symbol) != nil, "\(metric.symbol)")
        }
    }
}

extension SessionTests {
    @Test func connectionIsRememberedButSimulationIsTemporary() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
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
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let url = FileManager.default.temporaryDirectory.appending(path: suite)
        let session = VehicleSession(defaults: defaults, source: .simulation, snapshotURL: url)
        defer {
            session.stop()
            defaults.removePersistentDomain(forName: suite)
            if let preview = VehicleSnapshot.previewFile(for: url) {
                try? FileManager.default.removeItem(at: preview)
            }
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: url.appendingPathExtension("appearance"))
        }
        session.activate()
        session.setSimulatedFault(true)
        session.setSimulatedWarnings(true)
        session.preferences.units = .us
        session.preferences.fuelPrice = 3.785411784
        let fuel = try #require(session.readings[.fuel]?.value)
        let cost = try #require(session.readings[.fillCost]?.value)
        #expect(abs(cost - 70 * (1 - fuel / 100)) < 0.0001)
        #expect(VehicleSnapshot.forWidget(from: url)?.fillCost == Metric.fillCost.format(cost, .us))
        session.suspend()
        #expect(session.source == .obd)
        #expect(VehicleSnapshot.load(from: url) == nil)
        let entries = VehicleSnapshot.widgetTimeline(from: url)
        let preview = try #require(entries.first?.snapshot)
        #expect(preview.name == "Simulation")
        #expect(preview.fuelPercent == fuel)
        #expect(preview.fillCost == Metric.fillCost.format(cost, .us))
        #expect(preview.signs == [.engine, .abs, .slip, .airbag])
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
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = FileManager.default.temporaryDirectory.appending(path: suite + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let session = VehicleSession(defaults: defaults, snapshotURL: url)
        defer { session.stop() }
        session.selectVehicle(.camry)
        session.preferences.units = .us
        session.select(.simulation)
        session.suspend()
        #expect(VehicleSnapshot.load(from: url) == nil)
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

    @Test func dashboardTileLayouts() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = VehicleSession(defaults: defaults, source: .simulation)
        session.preferences.units = .us
        session.activate()
        defer { session.stop() }
        for (metric, value) in Drive.highway.readings(seconds: 12) {
            session.readings[metric]?.record(value)
        }
        try capture(session, name: "Narrow-Dark", width: 350)
        session.preferences.widgets = [
            .gauge(.speed), .gear, .tires, .gauge(.fuel), .gauge(.transmissionTemperature),
        ]
        try capture(session, name: "Narrow-Tiles", width: 350)
        session.preferences.widgets = [
            .tires, .gear, .gauge(.speed), .gauge(.rpm), .gauge(.transmissionTemperature),
        ]
        session.setSimulatedWarnings(true)
        try capture(session, name: "Wide-Tiles", width: 800)
        session.preferences.pricePerLiter = 1
        session.preferences.widgets = [
            .gauge(.speed), .calculation(.fillCost), .gear, .tires, .gauge(.fuel),
        ]
        try capture(session, name: "Wide-Cost", width: 800, scheme: .light)
        try capture(session, name: "Narrow-Cost", width: 350, scheme: .light)
    }

    private func capture(
        _ session: VehicleSession, name: String, width: CGFloat, scheme: ColorScheme = .dark
    ) throws {
        let view = Dashboard()
            .environment(session)
            .environment(\.horizontalSizeClass, width > 680 ? .regular : .compact)
            .environment(\.colorScheme, scheme)
        try Self.capture(view, name: name, size: CGSize(width: width, height: 600))
    }

    static func capture(_ view: some View, name: String, size: CGSize) throws {
        // A hosted view draws the scrollable gauges that ImageRenderer omits.
        let host = UIHostingController(rootView: view)
        let windows = UIApplication.shared.connectedScenes.compactMap {
            ($0 as? UIWindowScene)?.keyWindow
        }
        let window = try #require(windows.first)
        host.safeAreaRegions = []
        host.view.frame = CGRect(origin: .zero, size: size)
        window.addSubview(host.view)
        defer { host.view.removeFromSuperview() }
        host.view.layoutIfNeeded()
        let required = host.sizeThatFits(in: size)
        #expect(required.width <= size.width)
        #expect(required.height <= size.height)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            let complete = host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
            #expect(complete)
        }
        Attachment.record(try #require(image.pngData()), named: "\(name).png")
    }

    @Test func widgetAppearanceBeforeFirstDrive() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let url = FileManager.default.temporaryDirectory.appending(path: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: url.appendingPathExtension("appearance"))
        }
        let session = VehicleSession(defaults: defaults, snapshotURL: url)
        session.preferences.color = .mint
        session.preferences.appearance = .dark
        let expected = DashboardAppearance(theme: .dark, color: .mint)
        #expect(DashboardAppearance.load(beside: url) == expected)
        #expect(VehicleSnapshot.load(from: url) == nil)
        session.preferences.appearance = .system
        session.preferences.color = .blue
        #expect(DashboardAppearance.load(beside: url) == DashboardAppearance())
    }

    @Test func tireDiagramLayouts() throws {
        let mapped = Drive.tires(at: .now)
        var numbered = mapped
        numbered.order = nil
        #expect(numbered.summary(psi: false).contains("Sensor 1 228 kPa"))
        #expect(mapped.summary(psi: true).contains("Front left 33 psi"))
        #expect(numbered.wheels == nil)
        let size = CGSize(width: 330, height: 345)
        try render(TireDiagram(sample: numbered, units: .metric), "Tires-Unassigned", .light, size)
        try render(
            TireDiagram(sample: mapped, units: .us).environment(\.layoutDirection, .rightToLeft),
            "Tires-RTL", .dark, size)
    }

    @Test func homeScreenWidgetLayouts() throws {
        let sample = VehicleSnapshot(
            date: .now.addingTimeInterval(-720), name: "Toyota Camry", fuelPercent: 73,
            range: "293", distance: "14.2", distanceUnit: "mi",
            fillCost: "$17.48", tripCost: "$2.10")
        let limited = VehicleSnapshot(
            date: .now.addingTimeInterval(-7200), name: "Toyota Camry", fuelPercent: nil,
            range: nil, distance: "12.4", distanceUnit: "mi", warnings: [.engine])
        var flagged = sample
        flagged.warnings = [.engine, .abs, .brake, .slip, .airbag]
        let large = CGSize(width: 330, height: 345)
        let layouts: [(String, VehicleSnapshot?, ColorScheme, CGSize)] = [
            ("Widget", sample, .light, large), ("Widget-Dark", limited, .dark, large),
            ("Widget-Warnings", flagged, .dark, CGSize(width: 292, height: 311)),
            ("Widget-Empty", nil, .light, large),
            ("Widget-Empty-Small", nil, .dark, CGSize(width: 148, height: 148)),
        ]
        for (name, item, scheme, size) in layouts {
            let widget = VehicleOverview(snapshot: item).tint(DashboardAppearance().color.tint)
            try render(widget, name, scheme, size)
        }
        try render(
            VehicleOverview(snapshot: sample).tint(DialColor.mint.tint), "Widget-Mint", .dark, large
        )
    }

    private func render(_ widget: some View, _ name: String, _ scheme: ColorScheme, _ size: CGSize)
        throws
    {
        let view = widget.padding(16)
            .frame(width: size.width, height: size.height)
            .background(Color(uiColor: .systemBackground), in: .rect(cornerRadius: 32))
            .environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try #require(renderer.uiImage)
        #expect(image.size == size)
        Attachment.record(try #require(image.pngData()), named: "\(name).png")
    }
}
