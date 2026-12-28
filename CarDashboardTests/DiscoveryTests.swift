import Foundation
import SwiftUI
import Testing

@testable import CarDashboard

@MainActor
struct DiscoveryTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    @Test func followUpsKeepTheTestIDAndExportOnlyReversibleChanges() async throws {
        let recorder = SessionRecorder(directory: folder)
        defer {
            recorder.stop()
            try? FileManager.default.removeItem(at: folder)
        }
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
        let reopened = SessionRecorder(directory: folder)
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
            #expect(sent == ["ATCRA7C8", "STPX H:7C0,D:2141", "ATCRA"])
        }
    }

    @Test func guideRequiresANewStopAndSelectorBeforeCapture() async throws {
        for scenario in ["moving", "drive", "unknown", "park"] {
            let suite = UUID().uuidString
            let defaults = try #require(UserDefaults(suiteName: suite))
            let recorder = SessionRecorder(directory: folder)
            let adapter = TestAdapter()
            adapter.features = [.stpx]
            let session = VehicleSession(defaults: defaults, recorder: recorder, adapter: adapter)
            defer {
                session.stop()
                recorder.stop()
                try? FileManager.default.removeItem(at: folder)
                defaults.removePersistentDomain(forName: suite)
            }
            session.selectVehicle(.camry)
            session.startRecording(visit: recorder.nextVisit(after: nil))
            let guide = try #require(recorder.discovery)
            guide.select(.service)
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
                        session.queueCapture(guide)
                        #expect(guide.waiting)
                        if scenario == "moving" { return "7E8 03 41 0D 01" }
                    }
                    return "7E8 03 41 0D 00"
                case .camry(.selector):
                    if scenario == "unknown" { return "NO DATA" }
                    return scenario == "drive"
                        ? "7E8 06 61 25 00 00 00 10" : "7E8 06 61 25 00 00 00 80"
                case .camry(.serviceCounter):
                    reads += 1
                    return "7C8 03 61 41 32"
                case .camry: return "OK"
                default: throw ConnectionIssue.adapter
                }
            }
            await #expect(throws: ConnectionIssue.interrupted) {
                try await session.poll(using: reader)
            }
            #expect(!guide.waiting)
            #expect(reads == (scenario == "park" ? 1 : 0))
            #expect(recorder.report.steps["service"]?.passed == (scenario == "park"))
            #expect(session.oilReminder.counterMiles == nil)
            #expect(!session.activeAlarms.contains(.serviceDue))
            if scenario == "park" {
                try SessionTests.capture(
                    NavigationStack { DiscoveryView() }.environment(session), name: "Discovery",
                    size: CGSize(width: 350, height: 670))
            }
        }
    }
}
