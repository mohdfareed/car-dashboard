import Foundation

extension OBDReader {
    // Service 09 runs once per connection. Only the selected engine computer can identify it.
    func identify() async throws -> VehicleIdentity {
        func response(_ item: OBD.Information) async throws -> [UInt8] {
            try Task.checkCancellation()
            let reply = try await exchange(.information(item))
            guard let message = OBD.messages(reply)[ecu],
                message.starts(with: [0x49, item.rawValue])
            else { return [] }
            return Array(message.dropFirst(2))
        }

        let bitmap = try await response(.supported)
        guard bitmap.count == 4 else { return VehicleIdentity() }
        let available = OBD.supported(bitmap, after: 0)

        func records(_ item: OBD.Information, width: Int) async throws -> [[UInt8]] {
            guard available.contains(item.rawValue) else { return [] }
            let bytes = try await response(item)
            guard let count = bytes.first, count > 0, bytes.count == 1 + Int(count) * width
            else { return [] }
            return stride(from: 1, to: bytes.count, by: width).map {
                Array(bytes[$0..<($0 + width)])
            }
        }

        func text(_ bytes: [UInt8]) -> String? {
            guard bytes.allSatisfy({ $0 == 0 || (32...126).contains($0) }) else { return nil }
            let value = String(decoding: bytes, as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: " \0"))
            return value.isEmpty || value.contains("\0") ? nil : value
        }

        let numbers = try await records(.vin, width: 17)
        var identity = VehicleIdentity()
        if numbers.count == 1 { identity.vin = VIN(String(decoding: numbers[0], as: UTF8.self)) }
        identity.calibrations = try await records(.calibration, width: 16).compactMap(text)
        identity.verificationNumbers = try await records(.verification, width: 4).map {
            $0.map { String(format: "%02X", $0) }.joined()
        }
        identity.computer = try await records(.computer, width: 20).first.flatMap(text)
        return identity
    }
}
