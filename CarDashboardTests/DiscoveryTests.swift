import Foundation
import Testing

@testable import CarDashboard

@MainActor
struct DiscoveryTests {
    private let storage = TestStorage()

    @Test func followUpsKeepTheTestIDAndExportOnlyReversibleChanges() async throws {
        let recorder = SessionRecorder(directory: storage.directory)
        defer { recorder.stop() }
        let first = recorder.nextVisit(after: nil)
        recorder.start(visit: first)
        let guide = try #require(recorder.discovery)
        guide.select(.doors)
        let frames = [
            "620 00 00 00 00 00 00 00 00",
            "620 00 00 05 00 00 00 00 00",
            "620 00 00 01 00 00 00 00 00",
        ]
        var index = 0
        let reader = OBDReader { request in
            recorder.sent(request)
            let reply: String
            switch request {
            case .camry(.protocolNumber): reply = "A6"
            case .camry(.monitor):
                reply = frames[index]
                index += 1
            case .camry(.serviceCounter): reply = "7C8 03 61 41 2F"
            case .information: reply = TestECU.vin(TestECU.kentucky)
            case .current(0x0D): reply = "7E8 03 41 0D 00"
            default: reply = "OK"
            }
            recorder.received(reply, fragments: 1)
            return reply
        }
        _ = try await reader.exchange(.information(.vin))
        for _ in frames {
            guide.capture(try await reader.comparisonFrame(.doors) { true }, recorder: recorder)
        }
        #expect(guide.phase == .baseline)
        #expect(recorder.report.steps["doors"]?.passed == true)
        let miles = try await reader.camryServiceMiles()
        #expect(miles == 4700)
        _ = try await reader.current(0x0D)
        recorder.checkpoint(.tires, "No pressures", passed: false)
        recorder.checkpoint(.climate, "Baseline captured")
        recorder.stop()
        let url = try #require(recorder.files.first)
        let report = try IntegrationReport.load(url)
        #expect(report.visit == first)
        #expect(report.steps["tires"]?.passed == false)
        #expect(report.unfinished == "climate")
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(DiscoveryVisit(file: url) == first)
        #expect(text.contains("byte 2 mask 04 rising 04"))
        #expect(!text.contains("byte 2 mask 05"))
        #expect(!text.contains("7C8 03 61 41"))
        #expect(!text.contains("49 02") && !text.contains(TestECU.kentucky))
        for frame in frames { #expect(!text.contains(frame)) }
        Attachment.record(Data(text.utf8), named: "CX-discovery.jsonl")

        let followUp = recorder.nextVisit(after: report.visit)
        #expect(followUp.id == first.id && followUp.number == 2)
        recorder.start(visit: followUp)
        recorder.checkpoint(.tires, "4 pressure readings", passed: true)
        recorder.stop()
        let reopened = SessionRecorder(directory: storage.directory)
        reopened.refresh()
        #expect(reopened.nextVisit(after: first).number == 3)
        #expect(reopened.nextVisit(after: nil).id != first.id)
        #expect(try IntegrationReport.load(url).steps["tires"]?.passed == false)
    }

    @Test func comparisonIsFilteredSilentAndAlwaysRestoresNormalPolling() async throws {
        let cases: [(ComparisonSignal, String)] = [
            (.doors, "620"), (.headlights, "622"), (.hazards, "614"), (.climate, "382"),
        ]
        for (signal, id) in cases {
            var sent = [String]()
            let reader = OBDReader { request in
                sent.append(request.text)
                switch request {
                case .camry(.protocolNumber): return "6"
                case .camry(.monitor):
                    return "611 01 02 03 04 05 06 07 08\r\(id) 8 FF 00 00 00 00 00 00 11"
                default: return "OK"
                }
            }
            let sample = try await reader.comparisonFrame(signal) { true }
            #expect(sample == [0xFF, 0, 0, 0, 0, 0, 0, 0x11])
            #expect(
                sent == [
                    "ATDPN", "STPC", "STP31", "STCMM0", "ATCRA\(id)", "STFPA \(id),7FF",
                    "STM 1", "STPC", "ATAR", "STP33", "ATSH7DF",
                ])
        }
        var commands = [String]()
        let interrupted = OBDReader { request in
            commands.append(request.text)
            return request == .camry(.protocolNumber) ? "6" : "OK"
        }
        let sample = try await interrupted.comparisonFrame(.doors) { !commands.contains("STCMM0") }
        #expect(sample == nil && !commands.contains("STM 1"))
        #expect(Array(commands.suffix(4)) == ["STPC", "ATAR", "STP33", "ATSH7DF"])
        #expect(VehicleRequests.camry(features: [.stpx])?.comparison == nil)
        #expect(VehiclePolling(requests: .camry(features: [.stpx]), engineID: 0x7E9) == nil)
    }

    @Test func oilProbeValidatesReplyAndRestoresTheFilter() async throws {
        for (reply, expected): (String, Int?) in [
            ("7C8 03 61 41 0A", 1000), ("7C8 03 61 41 00", 0),
            ("7C8 03 61 41 FF", nil), ("7C8 04 61 41 01 02", nil),
            ("7C8 03 61 42 0A", nil), ("7E8 03 61 41 2D", nil), ("NO DATA", nil),
        ] {
            var sent = [String]()
            let reader = OBDReader { request in
                sent.append(request.text)
                return request == .camry(.serviceCounter) ? reply : "OK"
            }
            let value = try await reader.camryServiceMiles()
            #expect(value == expected)
            #expect(sent == ["ATCRA7C8", "STPX H:7C0,D:2141", "ATCRA7EX"])
        }
    }

    @Test func clusterFuelUsesTheSamePercentageAsOtherSources() async throws {
        let tank = Vehicle.camry.tankLiters
        #expect(CamrySignals.fuelPercent(0, tankLiters: tank) == 0)
        #expect(CamrySignals.fuelPercent(140, tankLiters: tank) == 100)
        #expect(CamrySignals.fuelPercent(141, tankLiters: tank) == nil)
        #expect(CamrySignals.fuelPercent(0xFF, tankLiters: tank) == nil)
        #expect(CamrySignals.fuelPercent(70, tankLiters: nil) == nil)
        let requests = try #require(VehicleRequests.camry(features: [.stpx]))
        let reader = OBDReader { $0 == .camry(.fuelInput) ? "7C8 03 61 29 46" : "OK" }
        let level = try await requests.fuelLevel?(reader)
        #expect(level == 50)
        let session = VehicleSession(defaults: storage.defaults)
        defer { session.stop() }
        session.preferences.pricePerLiter = 1
        session.identify(VehicleIdentity(vin: VIN(TestECU.kentucky)))
        session.obd.engineID = requests.engineID
        session.obd.configure(for: .camry, adapter: session.adapter)
        session.configure([], capabilities: session.obd.capabilities)
        session.record(.fuelLevel(level))
        #expect(session.readings[.fuelRemaining]?.value == 35)
        #expect(session.readings[.fillCost]?.value == 35)
        #expect(session.makeSnapshot(name: "Test", at: .now)?.fuelPercent == 50)
        session.obd.advertised = [0x2F]
        session.record(.fuelLevel(0))
        #expect(session.readings[.fuel]?.value == 50)
    }

    @Test func indicatorProbesKeepShortOrWrongRepliesOutOfWarnings() async throws {
        for reply in [
            "7C8 03 61 12 00", "7C8 03 61 12 FF", "7C9 03 61 12 00",
            "7C8 03 61 13 00", "NO DATA",
        ] {
            var sent: [String] = []
            let reader = OBDReader { request in
                sent.append(request.text)
                return request == .camry(.clusterSwitches) ? reply : "OK"
            }
            let probe = try await reader.camryClusterSwitches { true }
            #expect(sent == ["ATCRA7C8", "STPX H:7C0,D:2112", "ATCRA7EX"])
            #expect(probe?.byteCount == (reply == "7C8 03 61 12 00" ? 1 : nil))
            #expect(probe?.passengerBuckle == nil && probe?.oilPressure == nil)
            #expect(OBD.Request.camry(.clusterSwitches).recordableReply(reply) == nil)
        }
        let cluster = CamrySignals.clusterSwitches([0, 0x80, 0, 0, 0x10])
        #expect(cluster?.passengerBuckle == true && cluster?.checkEngine == false)
        #expect(cluster?.oilPressure == true)
        let body = CamrySignals.bodySwitches([0, 0, 0, 0, 0, 0x20, 0, 0x40])
        #expect(body?.doorOpen == true && body?.driverBuckle == true)
        #expect(CamrySignals.bodySwitches([0, 0]) == nil)
        #expect(CamrySignals.bodySwitches(Array(repeating: 0xFF, count: 8)) == nil)
    }

    @Test(
        arguments: [DiscoveryStep.service, .oilTemperature, .clusterSwitches, .bodySwitches],
        ["moving", "drive", "unknown", "park"])
    func vehicleCheckRequiresANewStopAndSelectorBeforeCapture(
        _ step: DiscoveryStep, _ scenario: String
    ) async throws {
        let recorder = SessionRecorder(directory: storage.directory)
        let adapter = TestAdapter()
        adapter.features = [.stpx, .stnMonitor]
        let session = VehicleSession(
            defaults: storage.defaults, recorder: recorder, adapter: adapter)
        defer {
            session.stop()
            recorder.stop()
        }
        session.selectVehicle(.camry)
        var speeds = 0
        var reads = 0
        let reader = OBDReader { request in
            switch request {
            case .setup: return "OK"
            case .information(.supported), .codes: return "NO DATA"
            case .current(0): return "7E8 06 41 00 00 08 00 00"
            case .current(0x0D):
                speeds += 1
                if speeds == 3 { throw ConnectionIssue.interrupted }
                if speeds == 2 {
                    session.record(.selector(.park))
                    session.startVehicleCheck()
                    let guide = try #require(recorder.discovery)
                    #expect(guide.pending.contains(step))
                    guide.pending = [step]
                    if scenario == "moving" { return "7E8 03 41 0D 01" }
                }
                return "7E8 03 41 0D 00"
            case .camry(.selector):
                if scenario == "unknown" { return "NO DATA" }
                return scenario == "drive"
                    ? "7E8 06 61 25 00 00 00 10" : "7E8 06 61 25 00 00 00 80"
            case .camry(.clusterSwitches):
                reads += 1
                return "7C8 07 61 12 00 81 00 00 10"
            case .camry(.protocolNumber): return "6"
            case .camry(.monitor):
                reads += 1
                return "620 00 00 00 00 00 20 00 40"
            case .camry(.serviceCounter):
                reads += 1
                return "7C8 03 61 41 32"
            case .camry(.oilCandidate):
                reads += 1
                return TestECU.reply([0x61, 0x51] + [UInt8](repeating: 0, count: 9) + [130])
            case .camry: return "OK"
            default: throw ConnectionIssue.adapter
            }
        }
        await #expect(throws: ConnectionIssue.interrupted) {
            try await session.poll(using: reader)
        }
        #expect(recorder.discovery?.waiting == false)
        #expect(reads == (scenario == "park" ? 1 : 0))
        #expect(recorder.report.steps[step.rawValue]?.passed == (scenario == "park"))
        #expect(!session.supported.contains(.fuel))
        #expect(session.readings[.fuel]?.value == nil)
        #expect(session.oilReminder.counterMiles == nil)
        #expect(!session.activeAlarms.contains(.serviceDue))
        #expect(!session.supported.contains(.oil))
        #expect(session.readings[.oil]?.value == nil)
        let candidate: VehicleAlert = step == .bodySwitches ? .doorOpen : .oilPressure
        if scenario == "park", step == .clusterSwitches || step == .bodySwitches {
            #expect(session.status(for: candidate) == .unverified)
            #expect(!session.sensorAlarms.contains(candidate))
            #expect(session.sensorState(candidate) == nil && session.activeAlarms.isEmpty)
        } else {
            #expect(session.unverifiedIndicators.isEmpty)
        }
        if scenario == "park", step != .service {
            recorder.stop()
            let file = try #require(recorder.files.first)
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(!text.contains("7E8 10 0C 61 51"))
            #expect(!text.contains("7C8 07 61 12"))
            #expect(!text.contains("620 00 00 00"))
            let report = try IntegrationReport.load(file)
            let rows = try #require(report.features).flatMap(\.rows)
            #expect(!rows.contains { $0.status == .waiting })
            #expect(rows.contains { $0.name == step.title && $0.status == .unverified })
            #expect(rows.contains { $0.name == Metric.speed.name && $0.status == .received })
            #expect(rows.contains { $0.name == Metric.oil.name && $0.status == .unavailable })
        }
    }
}
