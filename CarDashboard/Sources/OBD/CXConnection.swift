import CoreBluetooth
import Foundation

// OBDLink CX serial service. iOS performs bonding when notifications are enabled.
@Observable
final class CXConnection: NSObject, OBDAdapter, CBCentralManagerDelegate, CBPeripheralDelegate {
    let name = "OBDLink CX"
    let savedDeviceKey = "adapter"  // Preserve the original CX pairing.
    let pairingInstructions =
        "While parked, turn on the ignition and select your CX. Accept pairing within five minutes of powering it on."
    let features: Set<AdapterFeature> = [.backgroundConnection, .stpx, .stnKLine, .stnMonitor]

    private static let service = CBUUID(string: "FFF0")
    private static let notify = CBUUID(string: "FFF1")
    private static let write = CBUUID(string: "FFF2")
    private static let restorationID = "CarDashboard.CX"

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var selected: CBPeripheral?
    private var output: CBCharacteristic?
    private var pending: CheckedContinuation<String, Error>?
    private var buffer = ReplyBuffer()
    private var deadline: Task<Void, Never>?
    @ObservationIgnored private var nextCommand = ContinuousClock.now

    private(set) var devices: [AdapterDevice] = []
    private(set) var scanning = false
    private var preferred: UUID?
    @ObservationIgnored weak var recorder: SessionRecorder?
    @ObservationIgnored var onEvent: ((AdapterEvent) -> Void)?

    // Scanning may already be in progress when the user starts a recording.
    func recordStatus() {
        guard let central else { return }
        recorder?.log(.bluetooth, "Radio state", String(central.state.rawValue))
        if central.isScanning {
            recorder?.log(.bluetooth, "Scanning", "\(devices.count) matching adapters")
        } else if let selected {
            recorder?.log(.bluetooth, "Adapter state", String(selected.state.rawValue))
        }
    }

    func scan(preferred: UUID?) {
        close()
        self.preferred = preferred
        recorder?.log(.bluetooth, preferred == nil ? "Search for CX" : "Reconnect saved CX")
        #if targetEnvironment(simulator)
            fail(.unavailable)
        #else
            scanning = true
            central = CBCentralManager(
                delegate: self, queue: .main,
                options: [
                    CBCentralManagerOptionShowPowerAlertKey: false,
                    CBCentralManagerOptionRestoreIdentifierKey: Self.restorationID,
                ])
        #endif
    }

    private func stopScanning() {
        scanning = false
        if let central, central.isScanning { central.stopScan() }
        if selected == nil { deadline?.cancel() }
    }

    func connect(_ device: AdapterDevice) {
        guard let peripheral = peripherals[device.id], let central else { return }
        stopScanning()
        recorder?.log(.bluetooth, "Connecting")
        selected = peripheral
        onEvent?(.connecting)
        setDeadline(.seconds(40), issue: .pairing)
        central.connect(peripheral)
    }

    func close() {
        stopScanning()
        if let central, central.state == .poweredOn, let selected, selected.state != .disconnected {
            central.cancelPeripheralConnection(selected)
        }
        central?.delegate = nil
        central = nil
        resetPeripheral()
    }

    private func resetPeripheral() {
        deadline?.cancel()
        selected?.delegate = nil
        selected = nil
        output = nil
        peripherals.removeAll()
        devices.removeAll()
        buffer = ReplyBuffer()
        pending?.resume(throwing: CancellationError())
        pending = nil
    }

    private func fail(_ issue: ConnectionIssue, error: Error? = nil) {
        if let error = error as NSError? {
            recorder?.log(.bluetooth, "Core Bluetooth error", "Code \(error.code)")
        }
        recorder?.failed(issue, bytes: pending == nil ? 0 : buffer.count)
        close()
        onEvent?(.failed(issue))
    }

    private func setDeadline(_ duration: Duration, issue: ConnectionIssue, monitoring: Bool = false)
    {
        deadline?.cancel()
        let end = ContinuousClock.now + duration
        deadline = Task { [weak self] in
            if monitoring {
                try? await Task.sleep(for: .milliseconds(1500))
                guard !Task.isCancelled else { return }
                self?.stopMonitoring()
            }
            try? await Task.sleep(until: end, clock: .continuous)
            guard !Task.isCancelled, let self else { return }
            self.recorder?.log(.bluetooth, "Deadline expired")
            self.fail(issue)
        }
    }

    // STM 1 ends on the first matching frame. If the bus is quiet, interrupt it
    // with a space. A carriage return could repeat STM if a frame just arrived.
    private func stopMonitoring() {
        guard let selected, let output, pending != nil, buffer.beginInterrupt() else { return }
        selected.writeValue(Data([0x20]), for: output, type: .withResponse)
    }

    func exchange(_ request: OBD.Request) async throws -> String {
        // Pace every command, including extra diagnostics and multi-request scans.
        if nextCommand > .now { try await Task.sleep(until: nextCommand, clock: .continuous) }
        try Task.checkCancellation()
        guard let selected, let output, selected.state == .connected, pending == nil else {
            throw ConnectionIssue.interrupted
        }
        let bytes = Data((request.text + "\r").utf8)
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            buffer = ReplyBuffer()
            setDeadline(request.timeout, issue: .timeout, monitoring: request == .camry(.monitor))
            nextCommand = .now + .milliseconds(100)
            recorder?.sent(request)
            selected.writeValue(bytes, for: output, type: .withResponse)
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        guard central === self.central, let preferred,
            let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]
        else { return }
        // Wait for poweredOn before using the restored peripheral.
        selected = restored.first { $0.identifier == preferred }
        recorder?.log(.bluetooth, selected == nil ? "No match on restore" : "Restored saved CX")
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central else { return }
        recorder?.log(.bluetooth, "Radio state", String(central.state.rawValue))
        switch central.state {
        case .poweredOn:
            guard scanning else { return }
            onEvent?(.radioPower(true))
            if let selected {
                if selected.state == .connected { prepare(selected) }
                if selected.state == .disconnected { central.connect(selected) }
                return
            }
            // A pending Core Bluetooth connection waits for the saved CX to return.
            if let preferred,
                let known = central.retrievePeripherals(withIdentifiers: [preferred]).first
            {
                recorder?.log(.bluetooth, "Waiting for known adapter")
                selected = known
                central.connect(known)
                return
            }
            // Only first pairing uses an unfiltered, foreground name search.
            recorder?.log(.bluetooth, "Scanning")
            central.scanForPeripherals(withServices: preferred == nil ? nil : [Self.service])
        case .unauthorized: fail(.unauthorized)
        case .poweredOff:
            // Retain the manager so iOS can resume the pending connection when
            // Bluetooth comes back. No timer or repeated scan while the radio is off.
            resetPeripheral()
            scanning = true
            onEvent?(.radioPower(false))
        case .unsupported: fail(.unavailable)
        case .resetting: fail(.interrupted)
        case .unknown: break
        @unknown default: fail(.unavailable)
        }
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi: NSNumber
    ) {
        guard central === self.central, scanning, selected == nil,
            preferred == nil || preferred == peripheral.identifier,
            let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String
                ?? peripheral.name,
            name.localizedCaseInsensitiveContains(self.name),
            peripherals[peripheral.identifier] == nil
        else { return }
        recorder?.log(.bluetooth, "Discovered CX", "RSSI \(rssi.intValue)")
        peripherals[peripheral.identifier] = peripheral
        let device = AdapterDevice(id: peripheral.identifier, name: name)
        if preferred == device.id {
            connect(device)
        } else {
            devices.append(device)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === self.central, peripheral === selected else { return }
        prepare(peripheral)
    }

    private func prepare(_ peripheral: CBPeripheral) {
        guard peripheral.delegate !== self else { return }
        stopScanning()
        onEvent?(.connecting)
        setDeadline(.seconds(40), issue: .pairing)
        recorder?.log(.bluetooth, "Connected, discovering service")
        peripheral.delegate = self
        peripheral.discoverServices([Self.service])
    }

    func centralManager(
        _ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?
    ) {
        if central === self.central, peripheral === selected { fail(.pairing, error: error) }
    }

    func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?
    ) {
        if central === self.central, peripheral === selected { fail(.interrupted, error: error) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === selected else { return }
        guard error == nil,
            let service = peripheral.services?.first(where: { $0.uuid == Self.service })
        else { return fail(.missingService, error: error) }
        recorder?.log(.bluetooth, "Service found")
        peripheral.discoverCharacteristics([Self.notify, Self.write], for: service)
    }

    func peripheral(
        _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?
    ) {
        guard peripheral === selected else { return }
        guard error == nil, let characteristics = service.characteristics,
            let input = characteristics.first(where: {
                $0.uuid == Self.notify && $0.properties.contains(.notify)
            }),
            let output = characteristics.first(where: {
                $0.uuid == Self.write && $0.properties.contains(.write)
            })
        else { return fail(.missingService, error: error) }
        recorder?.log(.bluetooth, "Characteristics found, waiting for notifications")
        self.output = output
        if input.isNotifying {
            // A restored connection can already have its notification subscription.
            ready(peripheral)
        } else {
            peripheral.setNotifyValue(true, for: input)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard peripheral === selected, characteristic.uuid == Self.notify else { return }
        guard error == nil, characteristic.isNotifying else { return fail(.pairing, error: error) }
        ready(peripheral)
    }

    private func ready(_ peripheral: CBPeripheral) {
        deadline?.cancel()
        preferred = peripheral.identifier
        recorder?.check(.bluetooth, true, "CX ready")
        onEvent?(.ready(peripheral.identifier))
    }

    func peripheral(
        _ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?
    ) {
        guard peripheral === selected, characteristic === output, pending != nil else { return }
        guard error == nil else { return fail(.interrupted, error: error) }
        if let reply = buffer.acknowledge() { finish(reply) }
    }

    func peripheral(
        _ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard peripheral === selected, characteristic.uuid == Self.notify, pending != nil else {
            return
        }
        guard error == nil, let data = characteristic.value else {
            return fail(.interrupted, error: error)
        }
        do {
            if let reply = try buffer.append(data) { finish(reply) }
        } catch {
            fail(error)
        }
    }

    private func finish(_ reply: String) {
        deadline?.cancel()
        recorder?.received(reply, fragments: buffer.fragments)
        let continuation = pending
        pending = nil
        continuation?.resume(returning: reply)
    }
}

// The serial prompt and the BLE write acknowledgement can arrive in either order.
struct ReplyBuffer {
    private var data = Data()
    private var acknowledged = false
    private(set) var fragments = 0
    var count: Int { data.count }

    // Wait for the interrupt's own BLE acknowledgement as well as the prompt.
    mutating func beginInterrupt() -> Bool {
        guard acknowledged, !data.contains(0x3E) else { return false }
        acknowledged = false
        return true
    }

    mutating func acknowledge() -> String? {
        acknowledged = true
        return reply
    }

    mutating func append(_ fragment: Data) throws(ConnectionIssue) -> String? {
        fragments += 1
        data.append(fragment)
        guard data.count <= 8192 else { throw .oversizedReply }
        return reply
    }

    private var reply: String? {
        guard acknowledged, let end = data.firstIndex(of: 0x3E) else { return nil }
        return String(decoding: data[..<end], as: UTF8.self)
    }
}
