import Foundation

extension VehicleRequests {
    static func camry(features: Set<AdapterFeature>) -> Self? {
        // Confirming Park before the K-line switch also requires STPX.
        guard features.contains(.stpx) else { return nil }
        var requests = Self(
            engineID: 0x7E8,
            selector: { try await $0.gearSelector() },
            fluid: { try await $0.transmissionTemperature() },
            lights: { try await $0.warningLights() }, lampSignals: CamrySignals.lamps)
        requests.clusterSwitches = { try await $0.camryClusterSwitches(while: $1) }
        requests.serviceMiles = { try await $0.camryServiceMiles(while: $1) }
        requests.fuelLevel = { reader in
            let input = try await reader.camryFuelInput { !Task.isCancelled }
            return input.flatMap {
                CamrySignals.fuelPercent($0, tankLiters: Vehicle.camry.tankLiters)
            }
        }
        requests.oilCandidate = { try await $0.camryOilCandidate() }
        if features.contains(.stnKLine) {
            requests.tires = { try await $0.readTires() }
        }
        if features.contains(.stnMonitor) {
            requests.bodySwitches = { reader, active in
                try await reader.comparisonFrame(.doors, while: active).flatMap(
                    CamrySignals.bodySwitches)
            }
            requests.comparison = { try await $0.comparisonFrame($1, while: $2) }
            requests.odometer = { try await $0.camryOdometer(while: $1) }
        }
        return requests
    }
}

// Closed list of CX settings and read-only requests. STPX scopes a CAN header to one request.
enum CamryCommand: String {
    case selector = "STPX H:7E0,D:2125"
    case oilCandidate = "STPX H:7E0,D:2151"
    case fluid = "STPX H:7E1,D:2182"
    case brakeFilter = "ATCRA7B8"
    case warningLights = "STPX H:7B0,D:213D"
    case diagnosticFilter = "ATCRA7EX"

    case clusterFilter = "ATCRA7C8"
    case clusterSwitches = "STPX H:7C0,D:2112"
    case fuelInput = "STPX H:7C0,D:2129"
    case serviceCounter = "STPX H:7C0,D:2141"
    case doorFilter = "ATCRA620"
    case doorPass = "STFPA 620,7FF"
    case lightFilter = "ATCRA622"
    case lightPass = "STFPA 622,7FF"
    case hazardFilter = "ATCRA614"
    case hazardPass = "STFPA 614,7FF"
    case climateFilter = "ATCRA382"
    case climatePass = "STFPA 382,7FF"
    case odometer = "STPX H:7E0,D:2128"
    case rawCAN = "STP31"
    case silent = "STCMM0"
    case meterFilter = "ATCRA611"
    case meterPass = "STFPA 611,7FF"
    case monitor = "STM 1"
    case defaultFilters = "ATAR"

    case protocolNumber = "ATDPN"
    case stnProtocolNumber = "STPR"
    case closeProtocol = "STPC"
    case tireProtocol = "STP25"
    case disableKeepAlive = "ATSW00"
    case tireBaud = "STPBR 9600"
    case tester = "ATTAF0"
    case tireHeader = "ATSH822AF0"
    case tireSpacing = "STIP4 4"
    // Toyota K-line timing, 35 ms low and 15 ms high. StartCommunication to ECU 2A.
    // https://priuschat.com/threads/obdii-codes.73944/page-2
    case tireInit = "STIFI 35,15,812AF0811C"
    case pressure15 = "2115"
    case temperature16 = "2116"
    case pressure62 = "2162"
    case pressure38 = "2138"
    case pressure8A = "218A"
    case temperature48 = "2148"
    case temperature1A = "211A"
    case standardTester = "ATTAF1"
    case canProtocol = "STP33"
    case broadcast = "ATSH7DF"
}

extension OBDReader {
    private func send(_ command: CamryCommand) async throws -> String {
        try Task.checkCancellation()
        let reply = try await exchange(.camry(command))
        try Task.checkCancellation()
        return reply.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private func response(_ command: CamryCommand, ecu: UInt16, pid: UInt8) async throws -> [UInt8]?
    {
        let reply = try await send(command)
        return Self.camryPayload(reply, ecu: ecu, pid: pid)
    }

    static func camryPayload(_ reply: String, ecu: UInt16, pid: UInt8) -> [UInt8]? {
        guard let data = OBD.messages(reply, from: ecu)[ecu], data.starts(with: [0x61, pid]) else {
            return nil
        }
        return Array(data.dropFirst(2))
    }

    func gearSelector() async throws -> GearSelector? {
        try await response(.selector, ecu: 0x7E8, pid: 0x25).flatMap(CamrySignals.selector)
    }

    func transmissionTemperature() async throws -> Double? {
        try await response(.fluid, ecu: 0x7E9, pid: 0x82).flatMap(CamrySignals.fluidTemperature)
    }

    // Bare ATCRA re-enables automatic filtering on the next protocol selection.
    // Narrow reception immediately, even if the module gave no usable reply.
    private func filteredResponse(
        _ command: CamryCommand, filter: CamryCommand, ecu: UInt16, pid: UInt8,
        while active: () -> Bool = { true }
    ) async throws -> [UInt8]? {
        guard active(), try await send(filter) == "OK" else { return nil }
        let data = active() ? try await response(command, ecu: ecu, pid: pid) : nil
        guard try await send(.diagnosticFilter) == "OK" else {
            throw ConnectionIssue.filterRestore
        }
        return data
    }

    func warningLights() async throws -> WarningLights? {
        let data = try await filteredResponse(
            .warningLights, filter: .brakeFilter, ecu: 0x7B8, pid: 0x3D)
        return data.flatMap(CamrySignals.warnings)
    }

    func camryClusterSwitches(while active: () -> Bool) async throws -> IndicatorProbe? {
        let data = try await filteredResponse(
            .clusterSwitches, filter: .clusterFilter, ecu: 0x7C8, pid: 0x12, while: active)
        return data.flatMap(CamrySignals.clusterSwitches)
    }

    func camryServiceMiles(while active: () -> Bool = { true }) async throws -> Int? {
        let data = try await filteredResponse(
            .serviceCounter, filter: .clusterFilter, ecu: 0x7C8, pid: 0x41, while: active)
        return data.flatMap(CamrySignals.serviceMiles)
    }

    // OBDb 7C0.7C8.2129. The cluster's input scale varies by model.
    func camryFuelInput(while active: () -> Bool) async throws -> UInt8? {
        guard
            let data = try await filteredResponse(
                .fuelInput, filter: .clusterFilter, ecu: 0x7C8, pid: 0x29, while: active),
            data.count == 1, data[0] != 0xFF
        else { return nil }
        return data[0]
    }

    // OBDb CAMRY_EOT_V3, byte 9. Not verified for the 2010 V6.
    func camryOilCandidate() async throws -> Double? {
        guard let data = try await response(.oilCandidate, ecu: 0x7E8, pid: 0x51),
            data.indices.contains(9), data[9] != 0, data[9] != 0xFF
        else { return nil }
        return Double(data[9]) - 40
    }

    // The ELM protocol number can be unknown after restoring CAN with STP33.
    // Check the CX's native preset before switching buses a second time.
    private func isDiagnosticCAN() async throws -> Bool {
        let mode = try await send(.protocolNumber)
        if mode == "6" || mode == "A6" { return true }
        if !mode.isEmpty, mode.count <= 2, mode.allSatisfy(\.isHexDigit) { return false }
        return try await send(.stnProtocolNumber) == "33"
    }

    func camryOdometer(while active: () -> Bool) async throws -> OdometerReadings? {
        guard active() else { return nil }
        let standard = try await standardOdometer()
        guard active() else { return nil }
        let toyota = try await response(.odometer, ecu: 0x7E8, pid: 0x28)
        guard active() else { return nil }
        let meter = try await listen(filter: .meterFilter, pass: .meterPass, while: active)
        let broadcast = meter.map(Self.meterCandidate) ?? .unavailable
        return OdometerReadings(
            standard: standard, manufacturer: toyota.map(CamrySignals.odometer) ?? .unavailable,
            broadcast: broadcast)
    }

    // Candidate IDs from later Toyota models in opendbc. Compare changes only.
    // Each capture requests a single filtered frame in silent mode.
    func comparisonFrame(_ signal: ComparisonSignal, while active: () -> Bool) async throws
        -> [UInt8]?
    {
        let pair: (CamryCommand, CamryCommand) =
            switch signal {
            case .doors: (.doorFilter, .doorPass)
            case .headlights: (.lightFilter, .lightPass)
            case .hazards: (.hazardFilter, .hazardPass)
            case .climate: (.climateFilter, .climatePass)
            }
        guard let reply = try await listen(filter: pair.0, pass: pair.1, while: active), active()
        else { return nil }
        let id = pair.0.rawValue.suffix(3)
        for line in reply.split(whereSeparator: \.isNewline) {
            let hex = line.filter { !$0.isWhitespace }
            guard hex.hasPrefix(id), hex.allSatisfy(\.isHexDigit) else { continue }
            var payload = hex.dropFirst(3)
            if payload.count == 17, payload.first == "8" { payload = payload.dropFirst() }
            guard payload.count == 16 else { continue }
            return stride(from: 0, to: 16, by: 2).compactMap {
                UInt8(payload.dropFirst($0).prefix(2), radix: 16)
            }
        }
        return nil
    }

    // Restore CAN after no data, suspension or a rejected command. A transport
    // error terminates the connection and the next connection starts with ATZ.
    private func listen(filter: CamryCommand, pass: CamryCommand, while active: () -> Bool)
        async throws -> String?
    {
        guard active() else { return nil }
        guard try await isDiagnosticCAN(), active() else { return nil }
        guard try await send(.closeProtocol) == "OK" else { return nil }
        var result: String?
        for command in [CamryCommand.rawCAN, .silent, filter, pass, .monitor] {
            guard active() else { break }
            let reply = try await send(command)
            if command == .monitor {
                result = reply
            } else if reply != "OK" {
                break
            }
        }
        for command in [CamryCommand.closeProtocol, .defaultFilters, .canProtocol, .broadcast] {
            guard try await send(command) == "OK" else { throw ConnectionIssue.filterRestore }
        }
        return result
    }

    // 0x611 layout is a hypothesis for the XV40. Later Toyota clusters send
    // units in byte 3 and a big-endian count in bytes 4–7 (zero-based).
    // https://github.com/commaai/opendbc/blob/master/opendbc/dbc/generator/toyota/_toyota_2017.dbc
    static func meterCandidate(_ reply: String) -> OdometerReadings.Result {
        for line in reply.split(whereSeparator: \.isNewline) {
            let hex = line.filter { !$0.isWhitespace }
            guard hex.hasPrefix("611") else { continue }
            var data = hex.dropFirst(3)
            if data.count == 17, data.first == "8" { data = data.dropFirst() }
            guard data.count == 16, data.allSatisfy(\.isHexDigit),
                let flags = UInt8(data.dropFirst(6).prefix(2), radix: 16),
                let count = Int(data.suffix(8), radix: 16), (1...999_999).contains(count)
            else { return .unrecognized }
            switch (flags >> 1) & 3 {
            case 1: return .kilometers(Double(count))
            case 2: return .miles(count)
            default: return .unknownUnit(count)
            }
        }
        return .unavailable
    }

    // The US XV40 uses a separate K-line. Never interleave these reads with CAN requests.
    func readTires() async throws -> TireScanResult {
        guard try await isDiagnosticCAN(), try await send(.closeProtocol) == "OK" else {
            return .failure(.setup)
        }
        let result = try await tireSession()
        // Even a NO DATA response requires restoring CAN. A transport failure terminates
        // the entire session, so the next connection starts with the normal ATZ reset.
        for command: CamryCommand in [.closeProtocol, .standardTester, .canProtocol, .broadcast] {
            guard try await send(command) == "OK" else { throw ConnectionIssue.filterRestore }
        }
        return result
    }

    private func tireSession() async throws -> TireScanResult {
        // Don't leave the CX sending K-line keep-alives if Bluetooth drops mid-scan.
        for command: CamryCommand in [
            .tireProtocol, .disableKeepAlive, .tireBaud, .tester, .tireHeader, .tireSpacing,
        ] {
            guard try await send(command) == "OK" else { return .failure(.setup) }
        }
        guard CamryTires.initialized(try await send(.tireInit)) else {
            return .failure(.noResponse)
        }
        // Allow the tire module to settle once, before the first data request.
        try await Task.sleep(for: .milliseconds(300))
        return try await tireReadings()
    }

    func tireReadings(pressureCommands: [CamryCommand] = CamryTires.pressureCommands) async throws
        -> TireScanResult
    {
        for command in pressureCommands {
            let response = try await send(command)
            guard let pressures = CamryTires.decode(response, command: command),
                pressures.contains(where: { $0 != nil })
            else { continue }
            let date = Date.now
            var temperatures = [Double?](repeating: nil, count: pressures.count)
            // On the 15/16 module, 1A reports warning thresholds, not temperatures.
            let requests: [CamryCommand] =
                command == .pressure15 ? [.temperature16] : [.temperature48, .temperature1A]
            for request in requests {
                let reply = try await send(request)
                if let values = CamryTires.decode(reply, command: request),
                    values.count == pressures.count, values.contains(where: { $0 != nil })
                {
                    temperatures = values
                    break
                }
            }
            var sensors = pressures.indices.map {
                TireSample.Sensor(id: $0 + 1, kPa: pressures[$0], celsius: temperatures[$0])
            }
            // The module sends a fifth slot even when only four sensors report.
            if command == .pressure15, sensors.count == 5, pressures[4] == nil,
                temperatures[4] == nil
            {
                sensors.removeLast()
            }
            return .success(TireSample(date: date, sensors: sensors))
        }
        return .failure(.noPressures)
    }
}

// Toyota K-line 15/16 and ScanGauge Method 1. The later CAN layout is different.
// https://priuschat.com/threads/obdii-codes.73944/
// https://priuschat.com/threads/tpms-summary-thread.26135/page-3
// https://www.scangauge.com/toyota-tpms/
enum CamryTires {
    nonisolated static let pressureCommands: [CamryCommand] = [
        .pressure15, .pressure62, .pressure38, .pressure8A,
    ]

    // STIFI can print just the start response. With ATH1 also accept a complete KWP frame.
    static func initialized(_ reply: String) -> Bool {
        let hex = reply.filter { !$0.isWhitespace }
        if [6, 8].contains(hex.count) {
            return hex.hasPrefix("C1") && hex.allSatisfy(\.isHexDigit)
        }
        return hex.count == 14 && payload(hex)?.first == 0xC1
    }

    private static func payload(_ hex: String) -> ArraySlice<UInt8>? {
        guard [14, 20, 22].contains(hex.count), hex.allSatisfy(\.isHexDigit) else { return nil }
        let bytes = stride(from: 0, to: hex.count, by: 2).compactMap {
            UInt8(hex.dropFirst($0).prefix(2), radix: 16)
        }
        guard bytes.count == hex.count / 2, bytes[0] == 0x80 + UInt8(bytes.count - 4),
            bytes[1] == 0xF0, bytes[2] == 0x2A,
            bytes.dropLast().reduce(UInt8(0), &+) == bytes.last
        else { return nil }
        return bytes.dropFirst(3).dropLast()
    }

    static func decode(_ reply: String, command: CamryCommand) -> [Double?]? {
        guard let pid = UInt8(command.rawValue.suffix(2), radix: 16) else { return nil }
        for line in reply.split(whereSeparator: \.isNewline) {
            let hex = line.filter { !$0.isWhitespace }
            guard let data = payload(hex), data.count >= 6, data.starts(with: [0x61, pid])
            else { continue }
            return data.dropFirst(2).map { byte -> Double? in
                guard byte != 0xFF, byte != 0 else { return nil }
                let x = Double(byte)
                switch command {
                case .pressure62: return x >= 20 ? x * 5 - 100 : nil
                case .pressure15, .pressure38: return x >= 40 ? x * 2.5 - 100 : nil
                case .pressure8A: return x * 0.1975 * 6.894757
                case .temperature48: return x * 3 - 40
                case .temperature16, .temperature1A: return x - 40
                default: return nil
                }
            }
        }
        return nil
    }
}
