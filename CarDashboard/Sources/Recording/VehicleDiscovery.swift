import Foundation

enum DiscoveryStep: String, CaseIterable, Identifiable {
    case connection, engine, indicators, odometer, service, tires
    case doors, headlights, hazards, climate, electrical
    case drive, returnToPark

    var id: Self { self }
    var signal: ComparisonSignal? { ComparisonSignal(rawValue: rawValue) }
    var title: String {
        switch self {
        case .connection: "Connect the adapter"
        case .engine: "Start the engine"
        case .indicators: "Compare dashboard lights"
        case .odometer: "Check the odometer"
        case .service: "Check the oil counter"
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

    var startingPosition: String {
        switch self {
        case .doors: "Start with the driver’s door closed."
        case .headlights: "Start with the headlights off if safe."
        case .hazards: "Start with the hazards off."
        case .climate: "Leave the current temperature setting as it is."
        case .electrical: "Start with the engine running and the fan low."
        default: ""
        }
    }

    var action: String? {
        switch self {
        case .doors: "Open the driver’s door if safe."
        case .headlights: "Turn on the low beams."
        case .hazards: "Turn on the hazards."
        case .climate: "Change the cabin temperature setting."
        case .electrical: "Turn the cabin fan to high and wait a few seconds."
        default: nil
        }
    }
}

/// The recorder owns this state so the guide survives navigation, not a new recording.
@Observable
final class VehicleDiscovery {
    enum Phase { case baseline, changed, restored }
    let visit: DiscoveryVisit
    var step = DiscoveryStep.connection
    var waiting = false
    var driving = false
    var moved = false
    var message: String?
    private(set) var phase = Phase.baseline
    private var baseline: [UInt8]?
    private var changed: [UInt8]?
    var firstOdometer: OdometerReadings?
    var comparedOdometer: OdometerReadings?

    init(visit: DiscoveryVisit) { self.visit = visit }

    func select(_ step: DiscoveryStep) {
        interrupt()
        self.step = step
        comparedOdometer = nil
        driving = false
        message = nil
    }

    func resetConnection() {
        interrupt()
        firstOdometer = nil
        comparedOdometer = nil
        driving = false
        moved = false
    }

    func interrupt() {
        if waiting || phase != .baseline {
            message = "Capture interrupted. Restore the original setting and try again in Park."
        }
        waiting = false
        phase = .baseline
        baseline = nil
        changed = nil
    }

    func finish(_ detail: String, success: Bool, recorder: SessionRecorder) {
        guard recorder.discovery === self else { return }
        interrupt()
        message = detail
        driving = false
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

    func captureVoltage(_ voltage: Double?, recorder: SessionRecorder) {
        guard let voltage, voltage.isFinite else {
            finish(
                "No module voltage. Restore the fan setting.", success: false, recorder: recorder)
            return
        }
        waiting = false
        let reading = String(format: "%.2f V", voltage)
        switch phase {
        case .baseline:
            phase = .changed
            recorder.checkpoint(step, "Baseline · \(reading)")
        case .changed:
            phase = .restored
            recorder.checkpoint(step, "Fan on high · \(reading)")
        case .restored:
            finish("Fan restored · \(reading)", success: true, recorder: recorder)
        }
    }
}
