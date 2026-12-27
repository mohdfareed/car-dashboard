import Foundation
import SwiftUI
import Testing

@testable import CarDashboard

@MainActor
struct OdometerTests {
    @Test func manualRequestRequiresFreshSpeedAndPark() async throws {
        for scenario in ["moving", "drive", "park"] {
            let suite = UUID().uuidString
            let defaults = try #require(UserDefaults(suiteName: suite))
            let adapter = TestAdapter()
            adapter.features = [.stpx, .stnMonitor]
            let recorder = SessionRecorder(
                directory: FileManager.default.temporaryDirectory.appending(path: suite))
            let session = VehicleSession(defaults: defaults, recorder: recorder, adapter: adapter)
            defer {
                session.stop()
                defaults.removePersistentDomain(forName: suite)
            }
            session.selectVehicle(.camry)
            session.preferences.units = .us
            #expect(!session.canTestOdometer)
            var samples = 0
            var monitors = 0
            let transport = OBDReader { request in
                switch request {
                case .setup: return "OK"
                case .information(.supported), .codes: return "NO DATA"
                case .current(0): return "7E8 06 41 00 00 08 00 00"
                case .current(0x0D):
                    samples += 1
                    if samples == 3 { throw ConnectionIssue.interrupted }
                    if samples == 2 {
                        #expect(session.canTestOdometer)
                        session.requestOdometerTest()
                        #expect(!session.canTestOdometer)
                        if scenario == "moving" { return "7E8 03 41 0D 01" }
                    }
                    return "7E8 03 41 0D 00"
                case .camry(.selector):
                    return scenario == "drive"
                        ? "7E8 06 61 25 00 00 00 10" : "7E8 06 61 25 00 00 00 80"
                case .camry(.odometer):
                    #expect(scenario == "park")
                    return "NO DATA"
                case .camry(.protocolNumber): return "6"
                case .camry(.monitor):
                    monitors += 1
                    return "611 00 00 00 04 00 00 F2 B9"
                case .camry: return "OK"
                default: throw ConnectionIssue.adapter
                }
            }
            await #expect(throws: ConnectionIssue.interrupted) {
                try await session.poll(using: transport)
            }
            if scenario == "park" {
                #expect(monitors == 1)
                #expect(
                    session.odometerTest
                        == .finished(
                            .init(
                                standard: .notAdvertised, manufacturer: .unavailable,
                                broadcast: .miles(62137))))
                try SessionTests.capture(
                    DeveloperView().environment(session), name: "Odometer",
                    size: CGSize(width: 350, height: 650))
            } else {
                #expect(monitors == 0)
                #expect(session.odometerTest == .parkRequired)
            }
            session.selectVehicle(.generic)
            #expect(!session.canTestOdometer && session.odometerTest == .idle)
        }
    }

    @Test func comparesThreeIndependentReadingsAndRestoresCAN() async throws {
        var sent = [String]()
        let reader = OBDReader(
            exchange: { request in
                sent.append(request.text)
                switch request {
                case .current(0xA6): return "7E9 06 41 A6 00 00 00 01\r7E8 06 41 A6 00 0F 42 45"
                case .camry(.odometer): return "7E8 05 61 28 01 86 A0"
                case .camry(.protocolNumber): return "A6"
                case .camry(.monitor): return "611 00 00 00 04 00 00 F2 B9"
                default: return "OK"
                }
            }, supported: [0xA6])
        let readings = try await reader.camryOdometer { true }
        #expect(
            readings
                == OdometerReadings(
                    standard: .kilometers(100000.5), manufacturer: .kilometers(100000),
                    broadcast: .miles(62137)))
        #expect(
            sent == [
                "01A6", "STPX H:7E0,D:2128", "ATDPN", "STPC", "STP31", "STCMM0",
                "ATCRA611", "STFPA 611,7FF", "STM 1", "STPC", "ATAR", "STP33", "ATSH7DF",
            ])
    }

    @Test func missingDataAndRejectedFiltersDoNotLeakIntoPolling() async throws {
        for rejected in [true, false] {
            var sent = [OBD.Request]()
            let reader = OBDReader { request in
                sent.append(request)
                switch request {
                case .camry(.odometer): return "7E9 05 61 28 01 86 A0\r7E8 03 7F 21 12"
                case .camry(.protocolNumber): return "6"
                case .camry(.meterFilter) where rejected: return "?"
                case .camry(.monitor): return "STOPPED"
                default: return "OK"
                }
            }
            let readings = try await reader.camryOdometer { true }
            #expect(
                readings
                    == OdometerReadings(
                        standard: .notAdvertised, manufacturer: .unavailable,
                        broadcast: .unavailable))
            #expect(!sent.contains(.current(0xA6)))
            #expect(sent.contains(.camry(.monitor)) == !rejected)
            #expect(sent.suffix(4).map(\.text) == ["STPC", "ATAR", "STP33", "ATSH7DF"])
        }
    }

    @Test func stopsIfTheDiagnosticProtocolCannotBeRestored() async {
        let reader = OBDReader { request in
            switch request {
            case .camry(.protocolNumber): return "6"
            case .camry(.canProtocol): return "?"
            default: return "OK"
            }
        }
        await #expect(throws: ConnectionIssue.adapter) {
            try await reader.camryOdometer { true }
        }
    }

    @Test func rejectsOtherFramesAndWithholdsMileageFromRecordings() async throws {
        #expect(OBDReader.meterCandidate("610 00 00 00 04 00 00 F2 B9") == .unavailable)
        #expect(OBDReader.meterCandidate("611 00 00") == .unrecognized)
        #expect(OBDReader.meterCandidate("611 00 00 00 04 FF FF FF FF") == .unrecognized)
        #expect(OBDReader.meterCandidate("611 8 00 00 00 02 00 01 86 A0") == .kilometers(100000))
        #expect(OBDReader.meterCandidate("611 00 00 00 00 00 01 86 A0") == .unknownUnit(100000))
        #expect(CamrySignals.odometer([0xFF, 0xFF, 0xFF]) == .unrecognized)
        #expect(CamrySignals.odometer([0, 1]) == .unrecognized)
        for data in ["7E8 05 41 A6 00 01 86", "7E8 06 41 A6 FF FF FF FF"] {
            let reader = OBDReader(exchange: { _ in data }, supported: [0xA6])
            let reading = try await reader.standardOdometer()
            #expect(reading == .unrecognized)
        }
        #expect(OBD.Request.current(0xA6).recordableReply("7E8 06 41 A6 00 0F 42 45") == nil)
        #expect(OBD.Request.camry(.odometer).recordableReply("7E8 05 61 28 01 86 A0") == nil)
        #expect(OBD.Request.camry(.monitor).recordableReply("611 00 00 00 04 00 00 F2 B9") == nil)
    }

    @Test func quietMonitorWaitsForStopAcknowledgmentAndPrompt() throws {
        var buffer = ReplyBuffer()
        _ = buffer.acknowledge()
        let interrupt = buffer.beginInterrupt()
        #expect(interrupt)
        #expect(try buffer.append(Data("STOPPED\r>".utf8)) == nil)
        #expect(buffer.acknowledge() == "STOPPED\r")
        let repeated = buffer.beginInterrupt()
        #expect(!repeated)
    }
}
