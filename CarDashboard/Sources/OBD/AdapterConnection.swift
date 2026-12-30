import Foundation

struct AdapterDevice: Identifiable {
    let id: UUID
    let name: String
}

enum AdapterEvent {
    case radioPower(Bool)
    case connecting
    case ready(UUID)
    case failed(ConnectionIssue)
}

/// Each transport handles its own discovery, pairing and serialized command exchange.
@MainActor
protocol OBDAdapter: AnyObject, Observable {
    var name: String { get }
    var savedDeviceKey: String { get }
    var pairingInstructions: String { get }
    var features: Set<AdapterFeature> { get }
    var devices: [AdapterDevice] { get }
    var scanning: Bool { get }
    var onEvent: ((AdapterEvent) -> Void)? { get set }
    var recorder: SessionRecorder? { get set }

    func recordStatus()
    func scan(preferred: UUID?)
    func connect(_ device: AdapterDevice)
    func close()
    func exchange(_ request: OBD.Request) async throws -> String
}

/// Owns the saved adapter and the retry budget independently of the current trip.
@Observable
final class AdapterConnection {
    private let transport: any OBDAdapter
    private let defaults: UserDefaults
    private let recorder: SessionRecorder
    private(set) var savedID: UUID?
    private(set) var issue: ConnectionIssue?
    private(set) var limitedDiagnostics = false
    private var retry: Task<Void, Never>?
    @ObservationIgnored private var retried = false
    @ObservationIgnored private var waitingForReturn = false

    init(transport: any OBDAdapter, defaults: UserDefaults, recorder: SessionRecorder) {
        self.transport = transport
        self.defaults = defaults
        self.recorder = recorder
        savedID = defaults.string(forKey: transport.savedDeviceKey).flatMap(UUID.init(uuidString:))
        transport.recorder = recorder
    }

    var name: String { transport.name }
    var pairingInstructions: String { transport.pairingInstructions }
    var features: Set<AdapterFeature> { transport.features }
    var devices: [AdapterDevice] { transport.devices }
    var scanning: Bool { transport.scanning }
    var supportsBackground: Bool { features.contains(.backgroundConnection) }
    var retryScheduled: Bool { retry != nil }
    var canRetry: Bool {
        !scanning && !retryScheduled && issue != .unavailable && issue != .unauthorized
            && issue != .poweredOff
    }
    var status: String? {
        if issue == .poweredOff { return "Bluetooth off" }
        if retryScheduled { return "Retrying connection…" }
        guard scanning else { return nil }
        if !devices.isEmpty { return "Choose an adapter" }
        return savedID == nil ? "Searching for \(name)" : "Waiting for \(name)"
    }

    func radioPower(_ enabled: Bool) {
        if !enabled { issue = .poweredOff } else if issue == .poweredOff { issue = nil }
    }

    func remember(_ id: UUID) {
        savedID = id
        defaults.set(id.uuidString, forKey: transport.savedDeviceKey)
    }

    func forget() {
        savedID = nil
        defaults.removeObject(forKey: transport.savedDeviceKey)
    }

    func recordStatus() { transport.recordStatus() }
    func reader() -> OBDReader { OBDReader(exchange: transport.exchange) }

    func scan() {
        retried = false
        waitingForReturn = false
        beginScan()
    }

    private func beginScan(limited: Bool = false) {
        retry?.cancel()
        retry = nil
        issue = nil
        limitedDiagnostics = limited
        transport.scan(preferred: savedID)
    }

    func connect(_ device: AdapterDevice) {
        issue = nil
        transport.connect(device)
    }

    func disconnect(_ reason: ConnectionIssue? = nil, waitForDeparture: Bool = false) {
        retry?.cancel()
        retry = nil
        issue = reason
        recorder.log(
            .session, waitForDeparture ? "Polling stopped" : "Disconnected",
            reason?.localizedDescription)
        if !waitForDeparture { transport.close() }
    }

    func recover(from reason: ConnectionIssue, inBackground: Bool, allowBackground: Bool) {
        let engineSilent = reason == .ignition || reason == .noReply
        // An idle link lets iOS report departure without waking a parked adapter again.
        let wait = allowBackground && engineSilent && (inBackground || retried)
        disconnect(reason, waitForDeparture: wait)
        if inBackground && !allowBackground { return }
        if reason == .oversizedReply || reason == .filterRestore {
            // Reinitialize the saved adapter once without the optional bus changes.
            // A second overflow must not keep waking the adapter while parked.
            guard savedID != nil, !limitedDiagnostics else { return }
            recorder.log(.session, "Reconnecting without filter or protocol changes")
            beginScan(limited: true)
            return
        }
        if reason == .interrupted, savedID != nil {
            guard !waitingForReturn else { return }
            recorder.log(.session, "Waiting for adapter to return")
            waitingForReturn = true
            beginScan()
            return
        }
        guard !inBackground, !retried,
            [.ignition, .noReply, .timeout, .interrupted].contains(reason)
        else { return }
        retried = true
        recorder.log(.session, "Retry in 5 seconds")
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            self.beginScan(limited: self.limitedDiagnostics)
        }
    }

    func receivedSample(engineOrVehicleMoving: Bool, stable: Bool) {
        if engineOrVehicleMoving { waitingForReturn = false }
        if stable { retried = false }
    }
}
