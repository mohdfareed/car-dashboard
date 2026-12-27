import Foundation

// Service 01 also reports non-numeric states and vehicle-specific data without a widget.
struct AdditionalParameter: Identifiable {
    let id: UInt8
    private(set) var value: String?
    var request: String { OBD.Request.current(id).text }

    var name: String {
        switch id {
        case 0x03: "Fuel system status"
        case 0x13, 0x1D: "Oxygen sensor locations"
        case 0x1C: "Emissions standard"
        case 0x1E: "Power take-off"
        case 0x41: "Drive cycle monitor status"
        case 0x47: "Throttle B"
        case 0x48: "Throttle C"
        case 0x4A: "Accelerator pedal E"
        case 0x4B: "Accelerator pedal F"
        case 0x4C: "Commanded throttle"
        case 0x51: "Fuel type"
        case 0x52: "Ethanol content"
        case 0x5A: "Relative accelerator pedal"
        default: "Parameter \(request)"
        }
    }

    init(_ id: UInt8, bytes: [UInt8]? = nil) {
        self.id = id
        guard let bytes, let first = bytes.first else { return }
        switch id {
        case 0x03:
            let systems = [
                1: "Open loop (warm-up)", 2: "Closed loop", 4: "Open loop (load)",
                8: "Open loop (fault)", 16: "Closed loop (fault)",
            ]
            let states = bytes.prefix(2).filter { $0 != 0 }.compactMap { systems[Int($0)] }
            if !states.isEmpty { value = states.joined(separator: " · ") }
        case 0x13, 0x1D:
            let perBank = id == 0x13 ? 4 : 2
            let locations = (0..<8).filter { first & (1 << $0) != 0 }.map {
                "B\($0 / perBank + 1)S\($0 % perBank + 1)"
            }
            if !locations.isEmpty { value = locations.joined(separator: " · ") }
        case 0x1C:
            value =
                [
                    1: "OBD-II (CARB)", 2: "OBD (EPA)", 3: "OBD and OBD-II", 6: "EOBD",
                    7: "EOBD and OBD-II", 10: "JOBD", 11: "JOBD and OBD-II",
                ][Int(first)]
        case 0x1E: value = first & 1 == 0 ? "Off" : "On"
        case 0x47, 0x48, 0x4A, 0x4B, 0x4C, 0x52, 0x5A:
            value = (Double(first) / 255).formatted(.percent.precision(.fractionLength(1)))
        case 0x51:
            value =
                [
                    1: "Gasoline", 2: "Methanol", 3: "Ethanol", 4: "Diesel", 5: "LPG", 6: "CNG",
                    8: "Electric", 17: "Hybrid gasoline", 19: "Hybrid diesel",
                ][Int(first)]
        default: break
        }
        if value == nil { value = bytes.map { String(format: "%02X", $0) }.joined(separator: " ") }
    }
}
