import Foundation

/// Random test identity. Never derived from an adapter, VIN or person.
nonisolated struct DiscoveryVisit: Codable, Equatable {
    let id: UUID
    let number: Int
    var label: String { "Test \(id.uuidString.prefix(6)) · Visit \(number)" }
}

extension DiscoveryVisit {
    // The suffix lets the saved list identify visits without opening a multi-megabyte trace.
    nonisolated init?(file: URL) {
        let parts = file.deletingPathExtension().lastPathComponent.split(separator: "-")
        guard let last = parts.last, let number = Int(last), number > 0,
            let id = UUID(uuidString: parts.dropLast().suffix(5).joined(separator: "-"))
        else { return nil }
        self.init(id: id, number: number)
    }
}

/// One JSON object per line. Never serialize a CBPeripheral, Error, or vehicle identity.
nonisolated struct TraceEvent: Codable {
    enum Kind: String, Codable {
        case start, bluetooth, session, request, response, decoded, failure, alert, check,
            discovery, end
    }

    var ms = 0
    let kind: Kind
    let name: String
    var detail: String?
    var reply: String?
    var elapsedMS: Int?
    var passed: Bool?
    var visit: DiscoveryVisit?
    var features: [FeatureSection]?

    static let maxBytes = 6 * 1024 * 1024

    static func read(_ url: URL, visit: (Self) throws -> Void) throws {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: maxBytes + 1) ?? Data()
        guard data.count <= maxBytes else { throw CocoaError(.fileReadTooLarge) }
        let decoder = JSONDecoder()
        var start = data.startIndex
        // An interrupted write can leave an incomplete last line.
        for index in data.indices where data[index] == 10 {
            let event = try decoder.decode(Self.self, from: data[start..<index])
            if start == data.startIndex, event.kind != .start || event.name != "CarDashboard/1" {
                throw CocoaError(.fileReadCorruptFile)
            }
            try visit(event)
            start = index + 1
        }
        if start == data.startIndex { throw CocoaError(.fileReadCorruptFile) }
    }
}

extension OBD.Request {
    /// Only retain recognized responses to this exact request. Even hex can contain a VIN.
    func recordableReply(_ reply: String) -> String? {
        switch self {
        case .information, .current(0xA6), .camry(.odometer), .camry(.monitor),
            .camry(.clusterSwitches), .camry(.serviceCounter), .camry(.fuelInput),
            .camry(.oilCandidate):
            return nil
        default: break
        }
        let lines = reply.split(whereSeparator: \.isNewline)
        var continuing = Set<String>()
        for line in lines {
            let text = line.trimmingCharacters(in: .whitespaces).uppercased()
            if self == .camry(.protocolNumber), text == "UNKNOWN" { continue }
            if text == self.text
                || [
                    "OK", "?", "NO DATA", "STOPPED", "ERROR", "CAN ERROR",
                    "UNABLE TO CONNECT", "BUS INIT: ERROR", "BUFFER FULL", "SEARCHING...",
                    "BUS ERROR",
                    "DATA ERROR", "LV RESET", "ACT ALERT", "BUS BUSY", "FB ERROR",
                ].contains(text)
            {
                continue
            }
            let hex = text.replacingOccurrences(of: "SEARCHING...", with: "").filter {
                !$0.isWhitespace
            }
            guard !hex.isEmpty,
                hex.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) })
            else { return nil }
            switch self {
            case .camry(.protocolNumber), .camry(.stnProtocolNumber):
                guard hex.count <= 2 else { return nil }
                continue
            case .camry(.tireInit):
                guard
                    (hex.count == 6 || hex.count == 8) && hex.hasPrefix("C1")
                        || hex.count == 14 && hex.hasPrefix("83F02AC1")
                else { return nil }
                continue
            case .camry(let command) where command.rawValue.hasPrefix("21"):
                guard [20, 22].contains(hex.count),
                    hex.dropFirst(2).hasPrefix("F02A61" + command.rawValue.suffix(2))
                else { return nil }
                continue
            default: break
            }
            guard (7...19).contains(hex.count), !hex.count.isMultiple(of: 2) else { return nil }
            let ecu = String(hex.prefix(3))
            guard let id = UInt16(ecu, radix: 16), (0x700...0x7FF).contains(id) else { return nil }
            let frame = hex.dropFirst(3)
            if frame.first == "2", continuing.contains(ecu) { continue }
            guard frame.first == "0" || frame.first == "1" else { return nil }
            let payload = frame.dropFirst(frame.first == "1" ? 4 : 2)
            let prefix: String
            switch self {
            case .current(let pid): prefix = String(format: "41%02X", pid)
            case .freezeFrame(let pid): prefix = String(format: "42%02X", pid)
            case .codes(.stored): prefix = "43"
            case .codes(.pending): prefix = "47"
            case .codes(.permanent): prefix = "4A"
            case .camry(.selector): prefix = "6125"
            case .camry(.fluid): prefix = "6182"
            case .camry(.warningLights): prefix = "613D"
            default: return nil
            }
            guard payload.hasPrefix(prefix) || payload.hasPrefix("7F") else { return nil }
            if frame.first == "1" { continuing.insert(ecu) }
        }
        return reply
    }
}
