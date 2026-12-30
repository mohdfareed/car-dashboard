import Foundation
import OSLog
import UIKit

/// A single, explicitly started field test can include several attempts and reconnects.
@Observable
final class SessionRecorder {
    private let directory: URL
    private let writes = DispatchQueue(label: "CarDashboard.recording", qos: .utility)
    private let encoder = JSONEncoder()
    #if DEBUG
        private let liveTrace = ProcessInfo.processInfo.environment["CAR_DASHBOARD_TRACE"] == "1"
    #endif

    // A USB trace observes the same redacted events without creating or rotating saved tests.
    var capturing: Bool {
        #if DEBUG
            if liveTrace { return true }
        #endif
        return handle != nil
    }

    @ObservationIgnored private var handle: FileHandle?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var started = ContinuousClock.now
    @ObservationIgnored private var durationLimit = Duration.seconds(1800)
    @ObservationIgnored private var byteCount = 0
    @ObservationIgnored private var pending: (request: OBD.Request, ms: Int)?
    @ObservationIgnored private var decoded = Set<Metric>()
    @ObservationIgnored private var extra = Set<UInt8>()
    @ObservationIgnored var completedFeatures: (() -> [FeatureSection]?)?
    private(set) var remainingExtras = 0
    private(set) var decodedExtras = 0
    private(set) var active: URL?
    private(set) var files: [URL] = []
    private(set) var discovery: VehicleDiscovery?
    private(set) var report = IntegrationReport()
    private(set) var problem: String?

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Connection Tests")) {
        self.directory = directory
        #if DEBUG
            if liveTrace { log(.session, "Live trace started") }
        #endif
    }

    func refresh() {
        do {
            guard FileManager.default.fileExists(atPath: directory.path) else { return }
            files = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil
            ).filter { $0.pathExtension == "jsonl" && $0 != active }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        } catch { problem = "Couldn’t list saved tests." }
    }

    func nextVisit(after previous: DiscoveryVisit?) -> DiscoveryVisit {
        guard let previous else { return DiscoveryVisit(id: UUID(), number: 1) }
        // A follow-up launched from the first report still gets the next visit number.
        let visits = files.compactMap { DiscoveryVisit(file: $0) }
            .filter { $0.id == previous.id }.map(\.number)
        return DiscoveryVisit(id: previous.id, number: max(previous.number, visits.max() ?? 0) + 1)
    }

    func start(visit: DiscoveryVisit? = nil, duration: Duration = .seconds(1800)) {
        guard active == nil else { return }
        problem = nil
        do {
            var folder = directory
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try folder.setResourceValues(flags)
            let date = Date.now.ISO8601Format(.init(includingFractionalSeconds: true))
            let stamp = date.replacingOccurrences(of: ":", with: "-")
            let suffix =
                visit.map { "\($0.id.uuidString)-\($0.number)" }
                ?? String(UUID().uuidString.prefix(6))
            let url = folder.appending(path: "CX-\(stamp)-\(suffix).jsonl")
            try Data().write(
                to: url,
                options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
            handle = try FileHandle(forWritingTo: url)
            active = url
            discovery = visit.map { VehicleDiscovery(visit: $0) }
            pending = nil
            started = .now
            durationLimit = min(duration, .seconds(1800))
            byteCount = 0
            report = IntegrationReport()
            decoded.removeAll()
            extra.removeAll()
            remainingExtras = 0
            decodedExtras = 0
            let app = Bundle.main
            let version =
                app.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
            let build = app.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
            let device = UIDevice.current
            append(
                TraceEvent(
                    kind: .start, name: "CarDashboard/1",
                    detail:
                        "\(version) (\(build)) · \(device.model) · iOS \(device.systemVersion) · \(date)",
                    visit: visit))
            refresh()
            for old in files.dropFirst(4) { delete(old) }
            timer = Task { [weak self] in
                do { try await Task.sleep(for: duration) } catch { return }
                self?.stop("Time limit reached")
            }
        } catch { problem = "Couldn’t start recording. Check available storage." }
    }

    func stop(_ reason: String = "Finished") {
        guard let handle else { return }
        timer?.cancel()
        timer = nil
        pending = nil
        let features = completedFeatures?()?.map(\.completed)
        completedFeatures = nil
        append(TraceEvent(kind: .end, name: reason, features: features))
        self.handle = nil
        writes.sync { try? handle.close() }
        discovery = nil
        active = nil
        refresh()
    }

    func delete(_ url: URL) {
        guard files.contains(url), url != active else { return }
        do {
            try FileManager.default.removeItem(at: url)
            files.removeAll { $0 == url }
        } catch { problem = "Couldn’t delete this recording." }
    }

    private var milliseconds: Int {
        let elapsed = started.duration(to: .now).components
        return Int(elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000)
    }

    private func append(_ event: TraceEvent) {
        var event = event
        event.ms = milliseconds
        guard var data = try? encoder.encode(event) else { return }
        if event.kind == .end, byteCount + data.count + 1 > TraceEvent.maxBytes {
            event.features = nil
            guard let compact = try? encoder.encode(event) else { return }
            data = compact
        }
        data.append(10)
        #if DEBUG
            if liveTrace {
                let line = Data("CX_TRACE ".utf8) + data
                writes.async { try? FileHandle.standardOutput.write(contentsOf: line) }
            }
        #endif
        guard let handle else { return }
        if event.kind != .end {
            if started.duration(to: .now) >= durationLimit { return stop("Time limit reached") }
            // Reserve space for the final line even when JSON escaping expands a reply.
            if byteCount + data.count + 256 > TraceEvent.maxBytes {
                return stop("Size limit reached")
            }
        }
        byteCount += data.count
        if [.start, .check, .failure, .discovery, .end].contains(event.kind) {
            report.apply(event)
        }
        writes.async { [data, self] in
            do { try handle.write(contentsOf: data) } catch {
                Task { @MainActor in
                    guard self.handle === handle else { return }
                    self.problem = "Recording interrupted. Check available storage."
                    self.stop("Write failed")
                }
            }
        }
    }

    // Callers pass only fixed labels, numeric results and app-defined enum cases.
    func log(_ kind: TraceEvent.Kind, _ name: String, _ detail: String? = nil) {
        guard capturing else { return }
        append(TraceEvent(kind: kind, name: name, detail: detail))
    }

    func checkpoint(_ step: DiscoveryStep, _ detail: String, passed: Bool? = nil) {
        guard discovery != nil else { return }
        append(TraceEvent(kind: .discovery, name: step.rawValue, detail: detail, passed: passed))
    }

    func check(_ key: IntegrationReport.Check, _ passed: Bool, _ detail: String) {
        guard capturing else { return }
        if handle != nil, report.checks[key] == .init(passed: passed, detail: detail) { return }
        append(TraceEvent(kind: .check, name: key.rawValue, detail: detail, passed: passed))
    }

    func sent(_ request: OBD.Request) {
        guard capturing else { return }
        pending = (request, milliseconds)
        log(.request, request.text)
    }

    func received(_ reply: String, fragments: Int) {
        guard let pending else { return }
        self.pending = nil
        let safe = pending.request.recordableReply(reply)
        append(
            TraceEvent(
                kind: .response, name: pending.request.text,
                detail: "\(reply.utf8.count) bytes · \(fragments) packets"
                    + (safe == nil ? " · omitted" : ""),
                reply: safe, elapsedMS: milliseconds - pending.ms))
    }

    func failed(_ issue: ConnectionIssue, bytes: Int = 0) {
        guard capturing else { return }
        let stage = pending.map { " (\($0.request.text))" } ?? ""
        let message = "\(issue.localizedDescription)\(stage)"
        append(
            TraceEvent(
                kind: .failure, name: message, detail: "\(bytes) bytes buffered",
                elapsedMS: pending.map { milliseconds - $0.ms }))
        pending = nil
        Logger(subsystem: "CarDashboard", category: "Connection").error(
            "Test failed: \(message, privacy: .public)")
    }

    func reading(_ metric: Metric, value: Double?, background: Bool, usingAirFlow: Bool) {
        guard capturing else { return }
        log(.decoded, metric.rawValue, value.map { String($0) } ?? "No reading")
        if metric == .fuel || metric == .coolant {
            check(
                metric == .fuel ? .level : .coolant, value != nil,
                value == nil ? "No valid reading" : "Received")
        }
        guard value != nil else { return }
        if decoded.insert(metric).inserted { check(.readings, true, "\(decoded.count) measured") }
        if metric == .fuelRate { check(.fuel, true, "Fuel rate") }
        if metric == .airFlow && usingAirFlow { check(.fuel, true, "Estimated from airflow") }
        if background { check(.background, true, "Received a reading") }
    }
}

extension SessionRecorder {
    func scanned(_ update: Diagnostics) {
        guard capturing else { return }
        let total = CodeGroup.allCases.count
        if update.codes.count != total {
            check(.codes, false, "\(update.codes.count) of \(total) groups")
        } else if let count = update.codeCount {
            check(.codes, true, count == 1 ? "1 code" : "\(count) codes")
        } else {
            check(.codes, false, "Incomplete response")
        }
    }

    func settings(_ alerts: AlertSettings, background: Bool, authorized: Bool) {
        guard active != nil else { return }
        log(.session, "Background connection", background ? "On" : "Off")
        log(.alert, "Notifications", authorized ? "Authorized" : "Not authorized")
        log(
            .alert, "Enabled notifications",
            alerts.notifications.map(\.rawValue).sorted().joined(separator: ", "))
        let fuel = alerts.fuelPercent.map { "\($0)%" } ?? "off"
        let coolant = alerts.coolantCelsius.map { "\($0) °C" } ?? "off"
        let pressure = alerts.pressureKPa.map { "\($0) kPa" } ?? "off"
        let oil = alerts.oilCelsius.map { "\($0) °C" } ?? "off"
        let fluid = alerts.transmissionCelsius.map { "\($0) °C" } ?? "off"
        let voltage = alerts.voltage.map { "\($0.lowerBound)–\($0.upperBound) V" } ?? "off"
        log(
            .alert, "Limits",
            "Fuel \(fuel) · Coolant \(coolant) · Pressure \(pressure) · Oil \(oil) · Transmission \(fluid) · Voltage \(voltage)"
        )
    }

    func prepared(_ reader: OBDReader) {
        guard capturing else { return }
        check(.setup, true, "Engine responded")
        let metrics = Set(reader.parameters.map(\.metric))
        if !metrics.contains(.fuel) { check(.level, false, "Not advertised") }
        if !metrics.contains(.coolant) { check(.coolant, false, "Not advertised") }
        if metrics.isDisjoint(with: [.fuelRate, .airFlow]) {
            check(.fuel, false, "Not advertised")
        }
        if !reader.supported.contains(0x01) { check(.engineLight, false, "Not advertised") }
        log(.session, "Engine", String(format: "%03X", reader.ecu))
        capabilities(reader.supported, extraCount: reader.additionalParameters.count)
    }

    func extraReading(_ pid: UInt8, decoded: Bool) {
        guard discovery != nil, remainingExtras > 0, extra.insert(pid).inserted else {
            return
        }
        remainingExtras -= 1
        if decoded { decodedExtras += 1 }
        let status = decoded ? "decoded" : "unavailable"
        log(.decoded, String(format: "Additional %02X", pid), status)
        if remainingExtras == 0 {
            checkpoint(
                .engine, "\(decodedExtras) extra readings", passed: decodedExtras == extra.count)
        }
    }

    func capabilities(_ pids: Set<UInt8>, extraCount: Int) {
        extra.removeAll()
        remainingExtras = extraCount
        decodedExtras = 0
        guard !pids.isEmpty else { return }
        log(
            .session, "Supported PIDs",
            pids.sorted().map {
                String(format: "%02X", $0)
            }.joined(separator: " "))
    }

    func identification(_ info: VehicleIdentity, profile: Vehicle) {
        guard capturing else { return }
        let status: String
        if let vin = info.vin {
            status =
                vin.vehicle == profile ? "Matched \(profile.name)" : "VIN read · \(profile.name)"
        } else {
            status = "No valid VIN · \(profile.name)"
        }
        check(.identification, info.vin != nil, status)
        log(
            .session, "Identification",
            "Computer name \(info.computer != nil) · \(info.calibrations.count) calibrations · \(info.verificationNumbers.count) checks"
        )
    }
}
