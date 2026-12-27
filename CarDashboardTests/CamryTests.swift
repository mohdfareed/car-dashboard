import Foundation
import SwiftData
import Testing

@testable import CarDashboard

@MainActor
struct CamryTests {
    private func frame(_ pid: UInt8, _ data: [UInt8], source: UInt8 = 0x2A) -> String {
        let bytes: [UInt8] = [0x82 + UInt8(data.count), 0xF0, source, 0x61, pid] + data
        return (bytes + [bytes.reduce(0, &+)]).map { String(format: "%02X", $0) }.joined(
            separator: " ")
    }

    @Test func selectorRequiresOneSwitchAndTheCorrectModule() async throws {
        for (index, gear) in GearSelector.allCases.enumerated() {
            let flag = UInt8(0x80 >> index)
            let reader = OBDReader { request in
                #expect(request.text == "STPX H:7E0,D:2125")
                return String(
                    format: "7E8 10 09 61 25 12 00 02 %02X\r7E8 21 00 04 00 00 00 00 00", flag)
            }
            let position = try await reader.gearSelector()
            #expect(position == gear)
        }
        for reply in [
            "NO DATA", "7E8 03 7F 21 12", "7E8 05 61 25 00 00 10",
            "7E9 06 61 25 00 00 00 10", "7E8 06 61 26 00 00 00 10",
            "7E8 06 61 25 00 00 00 00", "7E8 06 61 25 00 00 00 C0",
        ] {
            let gear = try await OBDReader { _ in reply }.gearSelector()
            #expect(gear == nil)
        }
    }

    @Test func temperatureAndLampSamplingRestoreStandardFilter() async throws {
        var sent: [String] = []
        let reader = OBDReader { request in
            sent.append(request.text)
            switch request {
            case .camry(.fluid): return "7E8 06 61 82 20 10 80 00\r7E9 06 61 82 74 80 7F 80"
            case .camry(.warningLights): return "7B8 03 61 3D A0"
            default: return "OK"
            }
        }
        let temperature = try await reader.transmissionTemperature()
        let lamps = try await reader.warningLights()
        #expect(temperature == 76.5)
        #expect(lamps == WarningLights(abs: true, brake: false, slip: true))
        #expect(lamps?.airbag == nil)
        #expect(CamrySignals.warnings([0xFF]) == nil)
        #expect(CamrySignals.fluidTemperature([0xFF, 0xFF]) == nil)
        #expect(CamrySignals.fluidTemperature([0x70]) == nil)
        #expect(sent == ["STPX H:7E1,D:2182", "ATCRA7B8", "STPX H:7B0,D:213D", "ATCRA"])
        #expect(OBD.messages("7B8 03 61 3D A0").isEmpty)
    }

    @Test func tireDataRejectsInvalidRepliesAndKeepsSlotNumbers() throws {
        #expect(CamryTires.initialized("C1 E9 8F BD"))
        #expect(CamryTires.initialized("83 F0 2A C1 E9 8F D6"))
        #expect(!CamryTires.initialized("83 F0 2A C1 E9 8F D5"))
        #expect(!CamryTires.initialized("C1"))
        let valid = frame(0x62, [66, 0, 64, 0xFF])
        let pressures = try #require(CamryTires.decode(valid, command: .pressure62))
        #expect(pressures == [230, nil, 220, nil])
        #expect(CamryTires.decode(valid, command: .pressure38) == nil)
        for invalid in [
            String(valid.dropLast()), valid + " FF",
            valid.replacingOccurrences(of: "42", with: "43"),
            frame(0x62, [66, 64, 64]), frame(0x62, [65, 66, 66, 66], source: 0x2B), "NO DATA",
        ] {
            #expect(CamryTires.decode(invalid, command: .pressure62) == nil)
        }
        #expect(
            CamryTires.decode(frame(0x38, [132, 130, 127, 124, 0]), command: .pressure38)
                == [230, 225, 217.5, 210, nil])
        let alternate = try #require(
            CamryTires.decode(frame(0x8A, [167, 0, 0, 0]), command: .pressure8A))
        let pressure = try #require(alternate[0])
        #expect(abs(pressure - 227.41) < 0.1)
        #expect(
            CamryTires.decode(frame(0x48, [23, 0, 24, 0xFF]), command: .temperature48)
                == [29, nil, 32, nil])
        #expect(
            CamryTires.decode(frame(0x1A, [65, 0, 70, 0xFF]), command: .temperature1A)
                == [25, nil, 30, nil])
    }

    @Test func tireReadRestoresCANOnSuccessAndNoData() async throws {
        for supported in [true, false] {
            var sent: [String] = []
            let reader = OBDReader { request in
                sent.append(request.text)
                switch request {
                case .camry(.protocolNumber): return "A6\r"
                case .camry(.tireInit): return "C1 E9 8F BD\r"
                case .camry(.pressure38) where supported: return frame(0x38, [130, 128, 134, 0])
                case .camry(.temperature1A): return frame(0x1A, [71, 70, 68, 0])
                default: return request.text.hasPrefix("21") ? "NO DATA" : "OK"
                }
            }
            let sample = try await reader.readTires()
            #expect(sent.prefix(4) == ["ATDPN", "STPC", "STP25", "ATSW00"])
            #expect(sent.suffix(4) == ["STPC", "ATTAF1", "STP33", "ATSH7DF"])
            #expect(sent.contains("ATSH822AF0"))
            #expect(sample?.wheels == nil)
            if supported {
                let tires = try #require(sample)
                #expect(tires.sensors.map(\.kPa) == [225, 220, 235, nil])
                #expect(tires.sensors.map(\.celsius) == [31, 30, 28, nil])
                #expect(!sent.contains("218A"))
            } else {
                #expect(sample == nil)
                #expect(!sent.contains("2148"))
            }
        }
    }

    @Test func wrongProtocolAndFailedRestoreCannotLeakOntoTheBus() async throws {
        let unknown = OBDReader { request in
            #expect(request == .camry(.protocolNumber))
            return "A8"
        }
        let sample = try await unknown.readTires()
        #expect(sample == nil)
        let failed = OBDReader { request in
            switch request {
            case .camry(.protocolNumber): return "6"
            case .camry(.tireInit): return "BUS INIT: ERROR"
            case .camry(.canProtocol): return "?"
            default: return "OK"
            }
        }
        await #expect(throws: ConnectionIssue.adapter) { try await failed.readTires() }
    }

    @Test func parkedScanArmsOnlyAfterMotion() {
        var scan = ParkedScan()
        let start = Date.now
        let first = scan.checkSelector(speed: 0, at: start)
        #expect(first)
        let waiting = scan.checkSelector(speed: 0, at: start.addingTimeInterval(1))
        #expect(!waiting)
        scan.started()
        let parked = scan.checkSelector(speed: 0, at: start.addingTimeInterval(60))
        #expect(!parked)
        let moving = scan.checkSelector(speed: 25, at: start.addingTimeInterval(61))
        #expect(!moving)
        let stopped = scan.checkSelector(speed: 0, at: start.addingTimeInterval(62))
        #expect(stopped)
    }

    @Test func lowPressureNamesOnlyConfirmedWheels() {
        var sample = TireSample(
            date: .now,
            sensors: [
                .init(id: 1, kPa: 220, celsius: nil), .init(id: 2, kPa: 180, celsius: nil),
                .init(id: 3, kPa: 190, celsius: nil), .init(id: 4, kPa: nil, celsius: nil),
            ])
        let numbered = sample.lowPressureMessage(below: 200, units: .metric)
        #expect(numbered == "Sensor 2: 180 kPa, Sensor 3: 190 kPa")
        sample.order = [3, 1, 4, 2]
        let mapped = sample.lowPressureMessage(below: 200, units: .metric)
        #expect(mapped == "Front left: 190 kPa, Rear right: 180 kPa")
    }

    @Test func backgroundScanRequiresFreshParkConfirmation() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.set(UUID().uuidString, forKey: "adapter")
        let session = VehicleSession(defaults: defaults)
        defer {
            session.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        session.selectVehicle(.camry)
        session.suspend()
        var sequence: [String] = []
        let transport = OBDReader { request in
            switch request {
            case .setup: return "OK"
            case .information(.supported): return "NO DATA"
            case .current(0): return "7E8 06 41 00 00 08 00 00"
            case .current(0x0D):
                guard sequence.isEmpty else { throw ConnectionIssue.interrupted }
                sequence.append("stopped")
                return "7E8 03 41 0D 00"
            case .camry(.selector):
                sequence.append("park")
                return "7E8 06 61 25 00 00 00 80"
            case .camry(.protocolNumber):
                sequence.append("scan")
                throw ConnectionIssue.interrupted
            default: throw ConnectionIssue.adapter
            }
        }
        await #expect(throws: ConnectionIssue.interrupted) {
            try await session.poll(using: transport)
        }
        #expect(sequence == ["stopped", "park", "scan"])
    }

    @Test func onlyTheParkedCamryRequestsTiresAndPersistsAssignments() async throws {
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
        var requests = 0
        var scans = 0
        let transport = OBDReader { request in
            switch request {
            case .setup: return "OK"
            case .current(0): return "7E8 06 41 00 00 08 00 00"
            case .information(.supported): return "7E8 06 49 00 40 00 00 00"
            case .information(.vin): return TestECU.vin(TestECU.kentucky)
            case .codes: return "NO DATA"
            case .current(0x0D):
                requests += 1
                if requests == 7 {
                    #expect(session.tires == nil)
                    #expect(!session.canReadTires)
                    session.requestTires()
                    #expect(session.tireScan == .idle)
                }
                if requests == 14 { throw ConnectionIssue.interrupted }
                return requests < 7 ? "7E8 03 41 0D 12" : "7E8 03 41 0D 00"
            case .camry(.selector): return "7E8 06 61 25 00 00 00 80"
            case .camry(.fluid): return "7E9 04 61 82 74 80"
            case .camry(.warningLights): return "7B8 03 61 3D 80"
            case .camry(.protocolNumber):
                scans += 1
                #expect(session.readings[.speed]?.value == 0)
                return "A6"
            case .camry(.tireInit): return "C1 E9 8F BD"
            case .camry(.pressure62): return frame(0x62, [66, 64, 65, 65])
            case .camry(.temperature48): return frame(0x48, [23, 24, 22, 24])
            case .camry: return "OK"
            default: throw ConnectionIssue.adapter
            }
        }
        await #expect(throws: ConnectionIssue.interrupted) {
            try await session.poll(using: transport)
        }
        #expect(scans == 1)
        #expect(session.gear == .park)
        #expect(session.readings[.transmissionTemperature]?.value == 76.5)
        #expect(session.warningLights?.abs == true)
        #expect(session.warningLights?.airbag == nil)
        #expect(session.tires?.wheels == nil)
        #expect(session.supported.isSuperset(of: [.gear, .transmissionTemperature, .tirePressure]))
        for invalid in [[1, 2, 3], [1, 2, 3, 3], [1, 2, 3, 5]] {
            session.setTireOrder(invalid)
            #expect(session.tires?.wheels == nil)
        }
        session.setTireOrder([3, 1, 4, 2])
        #expect(session.tires?.wheels?.map(\.kPa) == [225, 230, 225, 220])
        let measured = try #require(session.tires)
        session.suspend()
        let restored = try #require(VehicleHistory(store: store).vehicles.first?.lastTires)
        #expect(restored == measured)
        #expect(session.tires == nil && session.warningLights == nil && session.gear == nil)
        session.select(.simulation)
        session.setTireOrder([2, 4, 3, 1])
        session.setSimulatedWarnings(true)
        #expect(session.warningLights?.airbag == true)
        #expect(session.history.vehicles.first?.tireOrder == [3, 1, 4, 2])
        session.select(.obd)
        #expect(!session.simulatedWarnings)
        #expect(session.warningLights == nil)
        session.forgetAdapter()
        #expect(session.history.vehicles.first?.tireOrder == [3, 1, 4, 2])
        #expect(VehicleSnapshot.forWidget(from: url) == nil)
    }

    @Test func changingProfileDuringParkConfirmationDiscardsTheReply() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let session = VehicleSession(defaults: defaults)
        defer {
            session.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        session.selectVehicle(.camry)
        var switched = false
        let reader = OBDReader { request in
            switch request {
            case .setup: return "OK"
            case .current(0): return "7E8 06 41 00 00 08 00 00"
            case .information(.supported), .codes: return "NO DATA"
            case .current(0x0D):
                if session.state == .live { throw ConnectionIssue.interrupted }
                return "7E8 03 41 0D 00"
            case .camry(.selector):
                session.selectVehicle(.generic)
                session.selectVehicle(.camry)
                switched = true
                return "7E8 06 61 25 00 00 00 80"
            default: throw ConnectionIssue.adapter
            }
        }
        await #expect(throws: ConnectionIssue.interrupted) { try await session.poll(using: reader) }
        #expect(switched)
        #expect(session.gear == nil)
        #expect(!session.supported.contains(.gear))
        #expect(session.tireScan == .idle)
    }

    @Test func anotherEngineCannotQueueCamryRequests() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let session = VehicleSession(defaults: defaults)
        defer {
            session.stop()
            defaults.removePersistentDomain(forName: suite)
        }
        session.selectVehicle(.camry)
        let reader = OBDReader { request in
            switch request {
            case .setup: return "OK"
            case .current(0): return "7E9 06 41 00 00 08 00 00"
            case .information(.supported): return "NO DATA"
            case .current(0x0D):
                if session.state == .live {
                    #expect(session.readings[.speed]?.value == 0)
                    #expect(!session.canReadTires)
                    session.requestTires()
                    #expect(session.tireScan == .idle)
                    throw ConnectionIssue.interrupted
                }
                return "7E9 03 41 0D 00"
            case .codes: return "NO DATA"
            default: throw ConnectionIssue.adapter
            }
        }
        await #expect(throws: ConnectionIssue.interrupted) { try await session.poll(using: reader) }
    }

    @Test func retryIsOnlyOfferedForRecoverableConnectionIssues() {
        let session = VehicleSession()
        for issue in [ConnectionIssue.unavailable, .poweredOff, .unauthorized] {
            session.stop(issue)
            #expect(!session.canRetryConnection)
        }
        session.stop(.timeout)
        #expect(session.canRetryConnection)
        session.select(.simulation)
        #expect(!session.canRetryConnection)
        session.stop()
    }
}
