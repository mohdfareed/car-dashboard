import Foundation
import Testing

@testable import CarDashboard

@MainActor
struct OBDTests {
    @Test func fragmentedNotificationWaitsForPrompt() throws {
        var buffer = ReplyBuffer()
        #expect(buffer.acknowledge() == nil)
        #expect(try buffer.append(Data("7E8 04 41 0C".utf8)) == nil)
        #expect(try buffer.append(Data(" 1A F8\r".utf8)) == nil)
        #expect(try buffer.append(Data(">".utf8)) == "7E8 04 41 0C 1A F8\r")
        var earlyReply = ReplyBuffer()
        #expect(try earlyReply.append(Data("OK\r>".utf8)) == nil)
        #expect(earlyReply.acknowledge() == "OK\r")
    }

    @Test func oversizedReplyIsRecoverableWithoutDecodingPartialData() throws {
        var buffer = ReplyBuffer()
        #expect(buffer.acknowledge() == nil)
        #expect(try buffer.append(Data(repeating: 0x20, count: 8192)) == nil)
        #expect(throws: ConnectionIssue.oversizedReply) {
            try buffer.append(Data(">".utf8))
        }
    }

    @Test func diagnosticSession() async throws {
        var requests: [String] = []
        var reader = OBDReader { request in
            requests.append(request.text)
            switch request.text {
            case "ATZ": return "ELM327 v2.3\r"
            case "0100": return "SEARCHING...\r7EA 06 41 00 00 08 00 00\r7E8 06 41 00 88 18 00 01\r"
            case "0120": return "7E8 06 41 20 00 02 00 01\r"
            case "0140": return "7E8 06 41 40 40 00 00 00\r"
            case "010C": return "7E8 04 41 0C 1A F8 00 00 00\r"
            case "010D": return "7EA 03 41 0D 72\r7E803410D3C\r"
            case "0101": return "7E8 06 41 01 81 07 65 04\r"
            case "03": return "7E8 04 43 01 04 55\r"
            case "07": return "7E8 02 47 00\r"
            case "0A": return "NO DATA\r"
            default: return "OK\r"
            }
        }
        try await reader.prepare()
        #expect(reader.ecu == 0x7E8)
        #expect(reader.parameters.map(\.metric) == [.coolant, .rpm, .speed, .fuel, .voltage])
        let speed = try await reader.current(0x0D)
        #expect(speed == [60])
        let bytes = try await reader.current(0x0C)
        #expect(bytes.flatMap(reader.parameters[1].decode) == 1726)
        let scan = try await reader.scan()
        #expect(scan.codes[.stored] == ["P0455"])
        #expect(scan.codes[.pending] == [])
        #expect(scan.codes[.permanent] == nil)
        #expect(scan.readiness?.checkEngine == true)
        #expect(scan.readiness?.storedCount == 1)
        #expect(scan.readiness?.monitors["Evaporative system"] == false)
        #expect(scan.readiness?.monitors["Misfire"] == true)
        #expect(
            requests == [
                "ATZ", "ATE0", "ATL0", "ATS1", "ATH1", "ATCAF1", "ATSP0",
                "0100", "0120", "0140", "010D", "010C", "0101", "03", "07", "0A",
            ])
    }

    @Test func ignoresBadFramesAndInvalidCodes() {
        #expect(OBD.messages("SEARCHING...7E8 03 41 0D 04")[0x7E8] == [0x41, 0x0D, 4])
        #expect(OBD.messages("7E8 04 41 0D 01\rNO DATA\r").isEmpty)
        #expect(OBD.messages("7E8 04 41 0D QQ 00\r").isEmpty)
        #expect(OBD.data([0x41, 0x0D, 0x30], pid: 0x0C) == nil)
        #expect(OBD.codes("7E8 04 43 03 04 20", group: .stored) == nil)
        #expect(OBD.codes("7E8 02 47 00", group: .stored) == nil)
        #expect(OBD.codes("NO DATA", group: .stored) == nil)
        #expect(OBD.codes("7E9 02 43 00", group: .stored) == nil)
        #expect(OBD.codes("7E9 02 43 00", group: .stored, engine: 0x7E9) == [])
        #expect(OBD.codes("7E8 04 43 01 00 00", group: .stored) == nil)
        #expect(Diagnostics(codes: [.stored: []]).codeCount == nil)
    }

    @Test func multiFrameCodes() {
        let response = "7E8 10 0A 43 04 03 00 41 01\r7E9 02 43 00\r7E8 21 82 02 C3 03 00 00 00\r"
        #expect(OBD.codes(response, group: .stored) == ["B0202", "C0101", "P0300", "U0303"])
        let broken = "7E8 10 0A 43 04 03 00 41 01\r7E8 22 82 02 C3 03 00 00 00\r"
        #expect(OBD.codes(broken, group: .stored) == nil)
    }

    @Test func refusesAbsentVehicle() async {
        var reader = OBDReader { $0.text.hasPrefix("AT") ? "OK" : "UNABLE TO CONNECT" }
        do {
            try await reader.prepare()
            Issue.record("An unresponsive ECU cannot provide live readings.")
        } catch {
            #expect(error as? ConnectionIssue == .ignition)
        }
    }

    @Test func sensorConversions() {
        let all = OBD.parameters
        #expect(Set(all.map(\.pid)).count == all.count)
        for parameter in all { #expect(parameter.decode([]) == nil) }
        func decode(_ metric: Metric, _ bytes: [UInt8]) -> Double? {
            all.first { $0.metric == metric }?.decode(bytes)
        }
        #expect(decode(.coolant, [130]) == 90)
        #expect(decode(.fuel, [255]) == 100)
        #expect(decode(.shortTrim2, [128]) == 0)
        #expect(decode(.vaporPressure, [0xFF, 0xFC]) == -1)
        #expect(decode(.voltage, [0x36, 0xB0]) == 14)
        #expect(decode(.lambda2, [128, 0, 1, 2]) == 1)
        #expect(decode(.rpm, [0x1F, 0x40]) == 2000)
        #expect(decode(.airFlow, [0x03, 0xE8]) == 10)
        #expect(decode(.fuelRate, [0x00, 0x78]) == 6)
        #expect(decode(.rpm, [0x1F]) == nil)
        #expect(decode(.lambda2, [128, 0, 1]) == nil)
        #expect(Metric.coolant.convert(100, .us) == 212)
        #expect(abs(Metric.speed.convert(100, .us) - 62.137) < 0.001)
    }

    @Test func pollingDoesNotStarveBackgroundMetrics() {
        var schedule = PollSchedule(OBD.parameters)
        let metrics = (0..<(3 * OBD.parameters.count)).compactMap { _ in
            schedule.next(widgets: [.rpm, .speed], detail: .fuel)?.metric
        }
        #expect(
            Set(metrics)
                == Set(Metric.sensors).subtracting([.gear, .transmissionTemperature, .tirePressure])
        )
        #expect(metrics.filter { $0 == .fuel }.count >= OBD.parameters.count)
        var full = PollSchedule(OBD.parameters)
        for _ in 0..<4 {
            let sample = (0..<6).compactMap { _ in
                full.next(widgets: Metric.allCases.reversed(), detail: nil)?.metric
            }
            #expect(sample.contains(.rpm))
            #expect(sample.contains(.speed))
            #expect(sample.contains(.fuelRate))
        }
        var camry = PollSchedule(OBD.parameters.filter { $0.metric != .fuelRate })
        for _ in 0..<4 {
            let sample = (0..<6).compactMap { _ in
                camry.next(widgets: Metric.allCases, detail: .coolant)?.metric
            }
            #expect(sample.contains(.coolant))
            #expect(sample.contains(.speed))
            #expect(sample.contains(.airFlow))
        }
    }

    @Test func backgroundReadsOnlyTripInputsAndOccasionalTankLevels() {
        let now = Date.now
        var schedule = PollSchedule(OBD.parameters)
        let samples = (0..<10).compactMap { _ in
            schedule.nextInBackground(usesAirFlow: false, alerts: AlertSettings(), at: now)?.metric
        }
        #expect(Set(samples) == [.rpm, .speed, .fuelRate, .fuel])
        #expect(samples.filter { $0 == .fuel }.count == 1)
        let later = now.addingTimeInterval(15)
        #expect(
            schedule.nextInBackground(usesAirFlow: false, alerts: AlertSettings(), at: later)?
                .metric == .fuel)

        var camry = PollSchedule(OBD.parameters.filter { $0.metric != .fuelRate })
        let estimates = (0..<6).compactMap { _ in
            camry.nextInBackground(usesAirFlow: true, alerts: AlertSettings(), at: now)?.metric
        }
        #expect(Set(estimates) == [.rpm, .speed, .airFlow, .fuel])
    }

    @Test func backgroundAlertsShareForegroundDeadlines() {
        let now = Date.now
        let alerts = AlertSettings(notifications: [.engine, .coolant], coolantCelsius: 110)
        var schedule = PollSchedule(OBD.parameters)
        schedule.recorded(1, at: now)
        schedule.recorded(5, at: now)
        let early = (0..<8).compactMap { _ in
            schedule.nextInBackground(usesAirFlow: false, alerts: alerts, at: now)?.metric
        }
        #expect(!early.contains(.coolant))
        let later = now.addingTimeInterval(10)
        let due = (0..<8).compactMap { _ in
            schedule.nextInBackground(usesAirFlow: false, alerts: alerts, at: later)?.metric
        }
        #expect(due.filter { $0 == .coolant }.count == 1)
        #expect(!schedule.needsReadiness(inBackground: true, alerts: alerts, at: later))
        let deadline = now.addingTimeInterval(15)
        #expect(schedule.needsReadiness(inBackground: true, alerts: alerts, at: deadline))
        #expect(!schedule.needsReadiness(inBackground: true, alerts: AlertSettings(), at: deadline))
    }

    @Test func additionalReadingsAreRestrictedToReportedPIDs() async throws {
        var reader = OBDReader { request in
            switch request {
            case .setup: "OK"
            case .current(0): "7E8 06 41 00 A0 18 20 11"
            case .current(0x20): "7E8 06 41 20 00 00 00 01"
            case .current(0x40): "7E8 06 41 40 40 00 80 01"
            case .current(0x60): "7E8 06 41 60 80 00 00 00"
            default: throw ConnectionIssue.adapter
            }
        }
        try await reader.prepare()
        #expect(reader.additionalParameters.map(\.id) == [0x03, 0x13, 0x1C, 0x51])
        var fuel = try #require(AdditionalParameter(0x51, bytes: [1]))
        #expect(fuel.value == "Gasoline")
        fuel.record([0xFF])
        #expect(fuel.value == nil)
        #expect(AdditionalParameter(0x03, bytes: [2, 0])?.value == "Closed loop")
        #expect(AdditionalParameter(0x13, bytes: [0x33])?.value == "B1S1 · B1S2 · B2S1 · B2S2")
        #expect(AdditionalParameter(0x61, bytes: [0x0A, 0xB0]) == nil)
    }
}

extension OBDTests {
    @Test func freezeFrameUsesOnlyTheSelectedECUAndCapturedValues() async throws {
        var sent: [String] = []
        let reader = OBDReader { request in
            sent.append(request.text)
            switch request.text {
            case "020200": return "7E8 05 42 02 00 04 55"
            case "020000": return "7E8 07 42 00 00 48 18 00 00"
            case "020500": return "7E8 04 42 05 00 80"
            case "020C00": return "7E8 05 42 0C 00 1A F8"
            case "020D00": return "7E9 04 42 0D 00 20\r7E8 04 42 0D 01 2A"
            default: throw ConnectionIssue.adapter
            }
        }
        let response = try await reader.freezeFrame()
        let frame = try #require(response)
        #expect(frame.code == "P0455")
        #expect(frame.values == [.coolant: 88, .rpm: 1726])
        #expect(sent == ["020200", "020000", "020500", "020C00", "020D00"])
    }

    @Test func noFrameWhenCauseIsAbsentOrMalformed() async throws {
        for reply in [
            "NO DATA", "7E8 05 42 02 00 00 00", "7E8 04 42 02 00 01",
            "7E8 05 41 02 00 04 55", "7E8 05 42 02 01 04 55",
        ] {
            let reader = OBDReader { request in
                #expect(request.text == "020200")
                return reply
            }
            let frame = try await reader.freezeFrame()
            #expect(frame == nil)
        }
    }

    @Test func reportLabelsSimulationAndUnknownServices() {
        var fault = Drive.diagnostics(fault: true)
        fault.codes[.pending] = nil
        let report = fault.summary(vehicle: .camry, source: .simulation, units: .us)
        #expect(report.contains("Simulation"))
        #expect(report.contains("Freeze frame · P0455"))
        #expect(report.contains("Pending · No response"))
        #expect(report.contains("mph"))
        #expect(!report.contains("7E8"))
    }
}
