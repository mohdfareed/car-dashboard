import Foundation

enum ConnectionIssue: LocalizedError {
    case unavailable, unauthorized, poweredOff, pairing, missingService, adapter,
        ignition, noReply, timeout, interrupted, oversizedReply, filterRestore

    var errorDescription: String? {
        switch self {
        case .unavailable: "Bluetooth LE is unavailable. Use Simulation to preview the dashboard."
        case .unauthorized: "Allow Bluetooth for Car Dashboard in Settings."
        case .poweredOff: "Turn on Bluetooth to connect."
        case .pairing: "Couldn’t connect. Check the adapter’s pairing instructions and try again."
        case .missingService: "The selected device doesn’t have the required Bluetooth service."
        case .adapter:
            "The adapter didn’t accept its setup commands. Reconnect the adapter and try again."
        case .oversizedReply: "The adapter sent too much data for a single reading."
        case .filterRestore: "The adapter couldn’t resume normal engine readings."
        case .ignition:
            "No engine computer responded. Check that the ignition is on and the adapter is firmly connected."
        case .noReply: "The engine computer stopped responding. Check the ignition."
        case .timeout: "The adapter timed out. Check its power."
        case .interrupted: "The Bluetooth connection ended. Move closer to the adapter."
        }
    }
}

struct OBDReader {
    let exchange: (OBD.Request) async throws -> String
    private(set) var ecu: UInt16 = 0x7E8
    private(set) var supported: Set<UInt8> = []
    private(set) var parameters: [OBD.Parameter] = []

    var additionalParameters: [AdditionalParameter] {
        supported.sorted().compactMap { AdditionalParameter($0) }
    }

    mutating func prepare() async throws {
        supported.removeAll()
        parameters.removeAll()
        for command in OBD.Setup.allCases {
            try Task.checkCancellation()
            let reply = try await exchange(.setup(command))
            guard command == .reset || reply.uppercased().contains("OK") else {
                throw ConnectionIssue.adapter
            }
        }

        let responses = OBD.messages(try await exchange(.current(0)))
        for id in responses.keys.sorted() {
            guard let bytes = OBD.data(responses[id], pid: 0) else { continue }
            let available = OBD.supported(bytes, after: 0)
            guard available.contains(0x0C) || available.contains(0x0D) else { continue }
            ecu = id
            supported = available
            break
        }
        guard !supported.isEmpty else { throw ConnectionIssue.ignition }

        for page: UInt8 in [0x20, 0x40, 0x60, 0x80, 0xA0, 0xC0] where supported.contains(page) {
            guard let bytes = try await current(page) else { break }
            supported.formUnion(OBD.supported(bytes, after: page))
        }
        parameters = OBD.parameters.filter { supported.contains($0.pid) }
    }

    func current(_ pid: UInt8) async throws -> [UInt8]? {
        try Task.checkCancellation()
        let reply = try await exchange(.current(pid))
        return OBD.data(OBD.messages(reply)[ecu], pid: pid)
    }

    func standardOdometer() async throws -> OdometerReadings.Result {
        guard supported.contains(0xA6) else { return .notAdvertised }
        guard let bytes = try await current(0xA6) else { return .unavailable }
        guard bytes.count == 4 else { return .unrecognized }
        let tenths = bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard tenths != .max else { return .unrecognized }
        return .kilometers(Double(tenths) / 10)
    }

    // Service 02, frame 0. Never substitute live readings for missing captured values.
    func freezeFrame() async throws -> FreezeFrame? {
        func data(_ pid: UInt8) async throws -> [UInt8]? {
            try Task.checkCancellation()
            let reply = try await exchange(.freezeFrame(pid))
            guard let bytes = OBD.messages(reply)[ecu], bytes.starts(with: [0x42, pid, 0]) else {
                return nil
            }
            return Array(bytes.dropFirst(3))
        }
        guard let cause = try await data(2), cause.count == 2,
            let code = OBD.code(cause[0], cause[1])
        else { return nil }
        let bitmap = try await data(0) ?? []
        let available = OBD.supported(bitmap, after: 0)
        var values: [Metric: Double] = [:]
        for parameter in OBD.parameters where available.contains(parameter.pid) {
            if let bytes = try await data(parameter.pid) {
                values[parameter.metric] = parameter.decode(bytes)
            }
        }
        return FreezeFrame(code: code, values: values)
    }

    func scan(includeFrame: Bool = false) async throws -> Diagnostics {
        var diagnostics = Diagnostics()
        if supported.contains(1), let bytes = try await current(1) {
            diagnostics.readiness = OBD.readiness(bytes)
        }
        for group in CodeGroup.allCases {
            try Task.checkCancellation()
            let reply = try await exchange(.codes(group))
            diagnostics.codes[group] = OBD.codes(reply, group: group, engine: ecu)
        }
        if let count = diagnostics.readiness?.storedCount, count > 0,
            diagnostics.codes[.stored]?.isEmpty == true
        {
            diagnostics.codes[.stored] = nil
        }
        if includeFrame
            && (diagnostics.readiness?.storedCount ?? 0 > 0
                || diagnostics.codes[.stored]?.isEmpty == false)
        {
            diagnostics.requestedFrame = true
            diagnostics.freezeFrame = try await freezeFrame()
        }
        diagnostics.scannedAt = .now
        return diagnostics
    }
}

/// Cycle between fast readings, dashboard tiles and all supported measurements.
struct PollSchedule {
    let parameters: [OBD.Parameter]
    private let fast: [OBD.Parameter]
    private let flow: OBD.Parameter?
    private var fastIndex = 0
    private var foregroundIndex = 0
    private var backgroundIndex = 0
    private var step = 0
    private var tripIndex = 0
    private var lastRead: [UInt8: Date] = [:]
    private var lastWasPeriodic = false

    init(_ parameters: [OBD.Parameter]) {
        self.parameters = parameters
        // Give range its first level in the first background slot, without an extra query.
        backgroundIndex = parameters.firstIndex { $0.metric == .fuel } ?? 0
        fast = parameters.filter { $0.metric == .speed || $0.metric == .rpm }
        flow =
            parameters.first { $0.metric == .fuelRate }
            ?? parameters.first { $0.metric == .airFlow }
    }

    // Foreground reads also satisfy deadlines when the app moves into the background.
    mutating func recorded(_ pid: UInt8, at now: Date = .now) {
        lastRead[pid] = now
    }

    func needsReadiness(inBackground: Bool, alerts: AlertSettings, at now: Date = .now) -> Bool {
        (!inBackground || alerts.notifications.contains(.engine))
            && now.timeIntervalSince(lastRead[1] ?? .distantPast) >= 15
    }

    // Leave at least one trip slot between periodic measurements.
    mutating func nextInBackground(
        usesAirFlow: Bool, alerts: AlertSettings, at now: Date = .now
    ) -> OBD.Parameter? {
        if tripIndex > 0, !lastWasPeriodic {
            let trip: [Metric: TimeInterval] = [.fuel: 15]
            let intervals = trip.merging(alerts.backgroundIntervals, uniquingKeysWith: min)
            let due = parameters.compactMap { parameter -> (OBD.Parameter, Date)? in
                guard let interval = intervals[parameter.metric] else { return nil }
                let deadline = (lastRead[parameter.pid] ?? .distantPast).addingTimeInterval(
                    interval)
                return deadline <= now ? (parameter, deadline) : nil
            }
            if let (parameter, _) = due.min(by: { $0.1 < $1.1 }) {
                lastWasPeriodic = true
                recorded(parameter.pid, at: now)
                return parameter
            }
        }
        lastWasPeriodic = false
        var inputs = fast
        if let flow, flow.metric == .fuelRate || usesAirFlow { inputs.append(flow) }
        guard !inputs.isEmpty else { return nil }
        defer { tripIndex += 1 }
        return inputs[tripIndex % inputs.count]
    }

    mutating func next(widgets: [Metric], detail: Metric?) -> OBD.Parameter? {
        guard !parameters.isEmpty else { return nil }
        step += 1
        if step % 3 == 1 {
            if let detail, let parameter = parameters.first(where: { $0.metric == detail }) {
                return parameter
            }
            if !fast.isEmpty {
                defer { fastIndex += 1 }
                return fast[fastIndex % fast.count]
            }
        } else if step % 3 == 2 {
            // Keep trip inputs fresh regardless of how many tiles are on the dashboard.
            if step % 6 == 2, let flow { return flow }
            if detail != nil, let speed = fast.first(where: { $0.metric == .speed }) {
                return speed
            }
            let requested = widgets + [.fuel]
            let active = requested.compactMap { metric in parameters.first { $0.metric == metric } }
            if !active.isEmpty {
                defer { foregroundIndex += 1 }
                return active[foregroundIndex % active.count]
            }
        }
        defer { backgroundIndex += 1 }
        return parameters[backgroundIndex % parameters.count]
    }
}
