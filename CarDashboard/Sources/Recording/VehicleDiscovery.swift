import Foundation

enum DiscoveryStep: String, CaseIterable, Identifiable {
    case connection, engine, indicators, odometer, service, fuelGauge, tires, oilTemperature
    case clusterSwitches, bodySwitches
    case doors, headlights, hazards, climate, electrical
    case drive, returnToPark

    var id: Self { self }
    var title: String {
        switch self {
        case .connection: "Connect the adapter"
        case .engine: "Start the engine"
        case .indicators: "Compare dashboard lights"
        case .clusterSwitches: "Instrument switches"
        case .bodySwitches: "Door and belt switches"
        case .odometer: "Odometer"
        case .oilTemperature: "Oil temperature probe"
        case .service: "Oil change counter"
        case .fuelGauge: "Compare the fuel gauge"
        case .tires: "Read tire pressures"
        case .doors: "Driver’s door"
        case .headlights: "Headlights"
        case .hazards: "Hazard lights"
        case .climate: "Climate control"
        case .electrical: "Electrical load"
        case .drive: "Optional drive"
        case .returnToPark: "Compare after driving"
        }
    }

}

/// The recorder owns this state so the guide survives navigation, not a new recording.
@Observable
final class VehicleDiscovery {
    enum Phase { case baseline, changed, restored }
    var startOnConnection = false
    var pending: [DiscoveryStep] = []
    let visit: DiscoveryVisit
    var step = DiscoveryStep.connection
    var waiting = false
    private(set) var phase = Phase.baseline
    private var baseline: [UInt8]?
    private var changed: [UInt8]?

    init(visit: DiscoveryVisit) { self.visit = visit }

    func select(_ step: DiscoveryStep) {
        interrupt()
        self.step = step
    }

    func cancelChecks() {
        startOnConnection = false
        resetConnection()
    }

    func resetConnection() {
        pending.removeAll()
        interrupt()
    }

    private func interrupt() {
        waiting = false
        phase = .baseline
        baseline = nil
        changed = nil
    }

    func finish(_ detail: String, success: Bool, recorder: SessionRecorder) {
        guard recorder.discovery === self else { return }
        interrupt()
        recorder.checkpoint(step, detail, passed: success)
    }

    // Look only for bits that flipped then returned. Never save a raw CAN frame.
    func capture(_ bytes: [UInt8]?, recorder: SessionRecorder) {
        guard recorder.discovery === self else { return }
        waiting = false
        guard let bytes, bytes.count == 8 else {
            finish(
                "No matching frame. Restore the original setting.", success: false,
                recorder: recorder)
            return
        }
        switch phase {
        case .baseline:
            baseline = bytes
            phase = .changed
            recorder.checkpoint(step, "Baseline captured")
        case .changed:
            changed = bytes
            phase = .restored
            recorder.checkpoint(step, "Change captured")
        case .restored:
            guard let baseline, let changed else { return interrupt() }
            let differences = bytes.indices.compactMap { i -> String? in
                let mask = (baseline[i] ^ changed[i]) & ~(baseline[i] ^ bytes[i])
                guard mask != 0 else { return nil }
                return String(format: "byte %d mask %02X rising %02X", i, mask, mask & changed[i])
            }
            if differences.isEmpty {
                finish("No reversible change detected.", success: false, recorder: recorder)
            } else {
                recorder.checkpoint(step, "Candidate only · " + differences.joined(separator: ", "))
                finish(
                    "A signal changed and returned to its starting value. It still needs verification.",
                    success: true, recorder: recorder)
            }
        }
    }

}
