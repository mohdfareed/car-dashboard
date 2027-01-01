import Foundation

/// A strict, in-memory replacement for CXConnection.exchange. Never skip ahead to a later retry.
private final class Tape {
    enum Missing: Error { case interrupted, omitted, mismatch }

    var requests: [TraceEvent] = []
    var index = 0
    private(set) var initialEngine: UInt16 = 0x7E8

    init(_ url: URL) throws {
        var finished = false
        try TraceEvent.read(url) { event in
            switch event.kind {
            case .request: requests.append(event)
            case .response:
                guard let last = requests.last, last.name == event.name, last.kind == .request
                else { throw Missing.mismatch }
                requests[requests.count - 1] = event
            case .discovery:
                let result = event.passed.map { $0 ? "Recorded" : "Follow up" } ?? "Step"
                print("\(event.ms) ms · \(result) · \(event.name) · \(event.detail ?? "")")
            case .start, .bluetooth, .session, .failure, .check, .end, .alert:
                if let visit = event.visit { print(visit.label) }
                if event.kind == .end { finished = true }
                if event.kind == .session, event.name == "Engine",
                    let engine = UInt16(event.detail ?? "", radix: 16),
                    !requests.contains(where: { $0.name == "ATZ" })
                {
                    initialEngine = engine
                }
                if event.kind == .alert, event.detail?.hasSuffix("no notification") == true {
                    break
                }
                let detail = event.detail.map { " · \($0)" } ?? ""
                let timing = event.elapsedMS.map { " · after \($0) ms" } ?? ""
                print("\(event.ms) ms · \(event.name)\(detail)\(timing)")
            default: break
            }
        }
        if !finished { print("Interrupted recording. Replaying complete events only.") }
    }

    func take(_ request: OBD.Request) throws -> String {
        try take(named: request.text)
    }

    func take(named name: String) throws -> String {
        guard index < requests.count, requests[index].name == name else {
            throw Missing.mismatch
        }
        let event = requests[index]
        index += 1
        guard event.kind == .response else { throw Missing.interrupted }
        // prepare() ignores the reset banner. No identification payload is replayed.
        if name == OBD.Setup.reset.rawValue { return "" }
        guard let reply = event.reply else { throw Missing.omitted }
        return reply
    }
}

@main
struct Replay {
    static func main() async {
        do {
            try await run(Tape(URL(fileURLWithPath: CommandLine.arguments[1])))
        } catch {
            FileHandle.standardError.write(
                Data("Invalid or unreadable Car Dashboard recording.\n".utf8))
            exit(1)
        }
    }

    private static func run(_ tape: Tape) async throws {
        guard !tape.requests.isEmpty else {
            print("No OBD requests recorded. Check the connection events above.")
            return
        }
        var reader = OBDReader(exchange: tape.take, ecu: tape.initialEngine)
        var successes = 0
        var skipped = 0
        var failures = 0
        var shown = Set<String>()
        while tape.index < tape.requests.count {
            let start = tape.index
            let entry = tape.requests[start]
            let command = entry.name
            let result: String?
            defer { if tape.index == start { tape.index += 1 } }
            do {
                switch command {
                case "ATZ":
                    reader = OBDReader(exchange: tape.take)
                    try await reader.prepare()
                    result = "\(reader.parameters.count) supported measurements"
                // Replay the recorded payloads independently of the version's adapter settings.
                // Never treat an old filter or baud rate as evidence for the new one.
                case "STIFI 25,25,812AF0811C", CamryCommand.tireInit.rawValue:
                    let startReply = try tape.take(named: command)
                    guard CamryTires.initialized(startReply) else { throw TireScanIssue.noResponse }
                    var commands = CamryTires.pressureCommands
                    // Older builds started at 2162. Never advance past a missing reply.
                    if tape.index < tape.requests.count,
                        tape.requests[tape.index].name == CamryCommand.pressure62.rawValue
                    {
                        commands.removeFirst()
                    }
                    let scan = try await reader.tireReadings(pressureCommands: commands)
                    result = try scan.get().summary(.kPa)
                case "ATDPN", CamryCommand.serviceCounter.rawValue, CamryCommand.odometer.rawValue,
                    "01A6":
                    skipped += 1
                    continue
                case CamryCommand.selector.rawValue:
                    result = try await reader.gearSelector()?.name
                case CamryCommand.fluid.rawValue:
                    result = try await reader.transmissionTemperature().map { "\($0) °C" }
                case CamryCommand.warningLights.rawValue:
                    let reply = try tape.take(.camry(.warningLights))
                    result = OBDReader.camryPayload(reply, ecu: 0x7B8, pid: 0x3D)
                        .flatMap(CamrySignals.warnings).map {
                            "Warning lights active: \($0.values.contains(true))"
                        }
                case "020200":
                    result = try await reader.freezeFrame()?.code
                case "03", "07", "0A":
                    let group: CodeGroup =
                        command == "03" ? .stored : command == "07" ? .pending : .permanent
                    result = OBD.codes(
                        try tape.take(.codes(group)), group: group, engine: reader.ecu
                    ).map { $0.isEmpty ? "0 codes" : $0.joined(separator: ", ") }
                default:
                    guard command.hasPrefix("01"), command.count == 4,
                        let pid = UInt8(command.suffix(2), radix: 16)
                    else {
                        skipped += 1
                        continue
                    }
                    let bytes = try await reader.current(pid)
                    if pid <= 0xC0, pid.isMultiple(of: 0x20) {
                        // A recording can start in the middle of capability discovery.
                        result = bytes.flatMap { page in
                            guard page.count == 4 else { return nil }
                            return "\(OBD.supported(page, after: pid).count) supported PIDs"
                        }
                    } else if pid == 1 {
                        result = bytes.flatMap(OBD.readiness).map {
                            "Engine lamp: \($0.checkEngine)"
                        }
                    } else if let parameter = OBD.parameters.first(where: { $0.pid == pid }) {
                        result = bytes.flatMap(parameter.decode).map {
                            "\(parameter.metric.rawValue) \($0)"
                        }
                    } else {
                        result = AdditionalParameter(pid, bytes: bytes)?.value
                    }
                }
                if let result {
                    successes += 1
                    if shown.insert(command).inserted {
                        print("\(entry.ms) ms · \(command) → \(result)")
                    }
                } else {
                    failures += 1
                    print("\(entry.ms) ms · \(command) → no decoded result")
                }
            } catch {
                failures += 1
                let failed = tape.requests[max(start, tape.index - 1)]
                print("\(failed.ms) ms · \(failed.name) → \(error)")
            }
        }
        print(
            "Replay: \(successes) decoded, \(failures) failed or unavailable, \(skipped) excluded or unhandled."
        )
    }
}
