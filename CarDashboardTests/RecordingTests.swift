import Foundation
import Testing

@testable import CarDashboard

@MainActor
struct RecordingTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    @Test func exportSyntheticConnection() async throws {
        let recorder = SessionRecorder(directory: folder)
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let session = VehicleSession(defaults: defaults, recorder: recorder)
        defer {
            session.stop()
            recorder.stop()
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: suite)
        }
        let vinReply = TestECU.vin(TestECU.kentucky)
        let address = UUID().uuidString
        let reader = OBDReader { request in
            recorder.sent(request)
            let reply: String
            switch request {
            case .setup(.reset): reply = "Private adapter \(address)"
            case .setup: reply = "OK"
            case .current(0): reply = "7E8 06 41 00 80 08 00 00"
            case .information(.supported): reply = "7E8 06 49 00 40 00 00 00"
            case .information(.vin): reply = vinReply
            case .current(1): reply = "7E8 06 41 01 00 07 00 00"
            case .current(0x0D):
                if session.diagnostics.scannedAt != nil {
                    recorder.failed(.timeout, bytes: 6)
                    throw ConnectionIssue.timeout
                }
                reply = "7E8 03 41 0D 00"
            case .codes(.stored): reply = "7E8 02 43 00"
            case .codes(.pending): reply = "7E8 02 47 00"
            case .codes(.permanent): reply = "7E8 02 4A 00"
            case .camry(.selector): reply = "7E8 06 61 25 00 00 00 80"
            case .camry(.protocolNumber): reply = "A6"
            case .camry(.tireInit): reply = "C1 E9 8F BD"
            case .camry(.pressure62): reply = "86 F0 2A 61 62 42 40 41 41 67"
            case .camry(.temperature48), .camry(.temperature1A): reply = "NO DATA"
            case .camry: reply = "OK"
            default: throw ConnectionIssue.adapter
            }
            recorder.received(reply, fragments: 1)
            return reply
        }
        session.startRecording()
        recorder.check(.bluetooth, true, "Synthetic adapter")
        await #expect(throws: ConnectionIssue.timeout) { try await session.poll(using: reader) }
        recorder.stop()
        let url = try #require(recorder.files.first)
        let report = try IntegrationReport.load(url)
        #expect(report.checks[.identification]?.passed == true)
        #expect(report.checks[.tires]?.passed == true)
        #expect(report.checks[.background] == nil)
        #expect(report.lastFailure?.contains("010D") == true)
        #expect(report.checks == recorder.report.checks)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(!text.contains(address))
        #expect(!text.contains(TestECU.kentucky))
        #expect(!text.contains("49 02"))
        #expect(!text.contains("7E8 21"))
        #expect(text.contains("7E8 03 41 0D 00"))
        #expect(text.contains("86 F0 2A"))
        Attachment.record(Data(text.utf8), named: "CX-synthetic.jsonl")
    }

    @Test func rejectIdentityAndUnexpectedResponses() {
        let vin = TestECU.vin(TestECU.kentucky)
        for request: OBD.Request in [
            .information(.vin), .information(.computer), .information(.calibration),
            .current(13), .camry(.selector), .setup(.reset), .camry(.pressure62),
        ] {
            #expect(request.recordableReply(vin) == nil)
            #expect(request.recordableReply(TestECU.kentucky) == nil)
        }
        let request = OBD.Request.current(13)
        #expect(request.recordableReply("7E8 03 41 0D 00\r" + vin) == nil)
        #expect(request.recordableReply("7E8 21 41 42 43 44 45 46 47") == nil)
        #expect(request.recordableReply("NO DATA") == "NO DATA")
    }

    @Test func optInRotationAndRecovery() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = SessionRecorder(directory: folder)
        recorder.sent(.current(13))
        recorder.received("7E8 03 41 0D 00", fragments: 1)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        for _ in 0..<7 {
            recorder.start()
            recorder.failed(.pairing)
            recorder.stop()
        }
        #expect(recorder.files.count == 5)
        let url = try #require(recorder.files.first)
        let original = try Data(contentsOf: url)
        var bytes = try #require(original.dropLast().lastIndex(of: 10)).advanced(by: 1)
        bytes += 3
        try original.prefix(bytes).write(to: url)
        let partial = try IntegrationReport.load(url)
        #expect(partial.end == nil)
        #expect(partial.lastFailure != nil)
        recorder.delete(url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
