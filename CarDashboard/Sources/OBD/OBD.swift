import Foundation

enum OBD {
    enum Setup: String, CaseIterable {
        case reset = "ATZ"
        case echoOff = "ATE0"
        case lineFeedsOff = "ATL0"
        case spacesOn = "ATS1"
        case headersOn = "ATH1"
        case automaticFormatting = "ATCAF1"
        case autoProtocol = "ATSP0"
    }

    enum Information: UInt8 {
        case supported = 0
        case vin = 2
        case calibration = 4
        case verification = 6
        case computer = 10
    }

    // Commands are constructed here. There is no free-form terminal or code-clearing service.
    enum Request: Equatable {
        case setup(Setup)
        case current(UInt8)
        case information(Information)
        case codes(CodeGroup)
        case freezeFrame(UInt8)
        case camry(CamryCommand)

        var text: String {
            switch self {
            case .setup(let command): command.rawValue
            case .current(let pid): String(format: "01%02X", pid)
            case .information(let item): String(format: "09%02X", item.rawValue)
            case .freezeFrame(let pid): String(format: "02%02X00", pid)
            case .codes(.stored): "03"
            case .codes(.pending): "07"
            case .codes(.permanent): "0A"
            case .camry(let command): command.rawValue
            }
        }

        var timeout: Duration {
            switch self {
            case .setup(.reset), .current(0): .seconds(15)
            default: .seconds(5)
            }
        }
    }

    // The CX returns 11-bit ISO-TP frames with headers on. Keep partial replies separate per ECU.
    static func messages(_ reply: String, from source: UInt16? = nil) -> [UInt16: [UInt8]] {
        var result = [UInt16: [UInt8]]()
        var partial = [UInt16: (length: Int, next: UInt8, payload: [UInt8])]()
        for line in reply.split(whereSeparator: \.isNewline) {
            let hex = line.replacingOccurrences(of: "SEARCHING...", with: "")
                .filter { !$0.isWhitespace && $0 != ">" }
            guard (5...19).contains(hex.count), hex.count % 2 == 1,
                hex.allSatisfy(\.isHexDigit),
                let ecu = UInt16(hex.prefix(3), radix: 16),
                source.map({ $0 == ecu }) ?? (0x7E8...0x7EF).contains(ecu)
            else { continue }
            var data = hex.dropFirst(3)
            var bytes = [UInt8]()
            while data.count >= 2, let byte = UInt8(data.prefix(2), radix: 16) {
                bytes.append(byte)
                data = data.dropFirst(2)
            }
            guard data.isEmpty, let pci = bytes.first else { continue }
            switch pci >> 4 {
            case 0 where pci > 0 && bytes.count > Int(pci):
                result[ecu] = Array(bytes[1...Int(pci)])
            case 1 where bytes.count == 8:
                let length = Int(pci & 15) * 256 + Int(bytes[1])
                guard length > 7 else { continue }
                partial[ecu] = (length, 1, Array(bytes.dropFirst(2)))
            case 2 where bytes.count > 1:
                guard var frame = partial[ecu], frame.next == pci & 15 else {
                    partial[ecu] = nil
                    continue
                }
                frame.payload.append(contentsOf: bytes.dropFirst())
                if frame.payload.count >= frame.length {
                    result[ecu] = Array(frame.payload.prefix(frame.length))
                    partial[ecu] = nil
                } else if bytes.count == 8 {
                    frame.next = (frame.next + 1) & 15
                    partial[ecu] = frame
                } else {
                    partial[ecu] = nil
                }
            default: break
            }
        }
        return result
    }

    static func data(_ response: [UInt8]?, pid: UInt8) -> [UInt8]? {
        guard let response, response.starts(with: [0x41, pid]), response.count > 2 else {
            return nil
        }
        return Array(response.dropFirst(2))
    }

    static func supported(_ bytes: [UInt8], after base: UInt8) -> Set<UInt8> {
        guard bytes.count >= 4, base <= 0xC0 else { return [] }
        return Set(
            (0..<32).compactMap { index in
                bytes[index / 8] & (0x80 >> (index % 8)) != 0 ? base + UInt8(index + 1) : nil
            })
    }

    static func readiness(_ bytes: [UInt8]) -> Readiness? {
        guard bytes.count == 4 else { return nil }
        var states = [String: Bool]()
        for (bit, name) in ["Misfire", "Fuel system", "Components"].enumerated() {
            if bytes[1] & (1 << bit) != 0 {
                states[name] = bytes[1] & (0x10 << bit) == 0
            }
        }
        // Spark-ignition engine monitors since codes were last cleared.
        if bytes[1] & 8 == 0 {
            let names = [
                "Catalyst", "Heated catalyst", "Evaporative system", "Secondary air",
                "A/C refrigerant", "Oxygen sensor", "Oxygen sensor heater", "EGR / VVT",
            ]
            for (bit, name) in names.enumerated() where bytes[2] & (1 << bit) != 0 {
                states[name] = bytes[3] & (1 << bit) == 0
            }
        }
        return Readiness(
            checkEngine: bytes[0] & 128 != 0, storedCount: Int(bytes[0] & 127), monitors: states)
    }

    static func code(_ high: UInt8, _ low: UInt8) -> String? {
        guard high != 0 || low != 0 else { return nil }
        let letter = ["P", "C", "B", "U"][Int(high >> 6)]
        return letter + String(format: "%02X%02X", high & 0x3F, low)
    }

    static func codes(_ reply: String, group: CodeGroup, engine: UInt16 = 0x7E8) -> [String]? {
        let service: UInt8 =
            switch group {
            case .stored: 0x43
            case .pending: 0x47
            case .permanent: 0x4A
            }
        var found = Set<String>()
        var engineReplied = false
        for (ecu, bytes) in messages(reply) where bytes.first == service {
            guard bytes.count >= 2, bytes.count >= 2 + 2 * Int(bytes[1]) else { return nil }
            if ecu == engine { engineReplied = true }
            for index in 0..<Int(bytes[1]) {
                let high = bytes[index * 2 + 2]
                let low = bytes[index * 2 + 3]
                guard let code = code(high, low) else { return nil }
                found.insert(code)
            }
        }
        return engineReplied || !found.isEmpty ? found.sorted() : nil
    }
}
