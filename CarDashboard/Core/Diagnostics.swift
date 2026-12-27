import Foundation

enum Source: String {
    case simulation = "Simulation"
    case obd = "OBD-II"
}

enum Vehicle: String, CaseIterable, Codable {
    case generic, camry
    var name: String { self == .camry ? "Toyota Camry" : "My Car" }
    var details: String { self == .camry ? "2010 · 3.5L V6 · US" : "Standard OBD-II" }
    var tankLiters: Double? { self == .camry ? 70 : nil }
    // EPA combined rating for the US 2010 Camry 3.5 L automatic, in km per liter.
    var ratedKmPerLiter: Double? { self == .camry ? 23 * 1.609344 / 3.785411784 : nil }
}

enum GearSelector: String, CaseIterable {
    case park = "P"
    case reverse = "R"
    case neutral = "N"
    case drive = "D"

    var name: String {
        switch self {
        case .park: "Park"
        case .reverse: "Reverse"
        case .neutral: "Neutral"
        case .drive: "Drive"
        }
    }
}

struct WarningLights: Equatable {
    let abs: Bool
    let brake: Bool
    let slip: Bool
    var airbag: Bool?

    var active: Bool { abs || brake || slip || airbag == true }
}

enum CodeGroup: String, CaseIterable, Identifiable {
    case stored = "Stored"
    case pending = "Pending"
    case permanent = "Permanent"

    var id: Self { self }
}

struct Readiness: Equatable {
    let checkEngine: Bool
    let storedCount: Int
    let monitors: [String: Bool]
}

struct FreezeFrame {
    let code: String
    let values: [Metric: Double]
}

struct Diagnostics {
    var freezeFrame: FreezeFrame?
    var requestedFrame = false

    var readiness: Readiness?
    // Missing groups have not been read. An empty array is a successful zero-code response.
    var codes: [CodeGroup: [String]] = [:]
    var scannedAt: Date?

    var codeCount: Int? {
        let count = Set(codes.values.joined()).count
        // No reply to a service is different from a conclusive zero.
        if count == 0
            && (codes.count < CodeGroup.allCases.count || (readiness?.storedCount ?? 0) > 0)
        {
            return nil
        }
        return count
    }
}

struct Sample: Identifiable {
    let date: Date
    let value: Double
    var id: Date { date }
}

@Observable
final class Reading {
    private(set) var value: Double?
    private(set) var history: [Sample] = []
    private(set) var updatedAt: Date?

    func record(_ value: Double?, at date: Date = .now) {
        self.value = value
        guard let value else { return }
        updatedAt = date
        if let last = history.last, date.timeIntervalSince(last.date) < 0.9 { return }
        history.removeAll { date.timeIntervalSince($0.date) > 60 }
        history.append(Sample(date: date, value: value))
    }

    func expire(before limit: Date) {
        if value != nil, let updatedAt, updatedAt < limit { value = nil }
    }
}

extension Diagnostics {
    /// Use only known fields. Raw replies and persistent device identifiers stay out.
    func summary(vehicle: Vehicle, source: Source, units: DisplayUnits) -> String {
        var lines = ["Car Dashboard · \(source.rawValue)", "\(vehicle.name) · \(vehicle.details)"]
        if let scannedAt { lines.append("Scanned \(scannedAt.ISO8601Format())") }
        if let readiness {
            lines.append("Check engine light \(readiness.checkEngine ? "on" : "off")")
            lines.append("Stored code count \(readiness.storedCount)")
            for key in readiness.monitors.keys.sorted() {
                lines.append("\(key) · \(readiness.monitors[key] == true ? "Ready" : "Incomplete")")
            }
        }
        for group in CodeGroup.allCases {
            let list = codes[group].map { $0.isEmpty ? "None" : $0.joined(separator: ", ") }
            lines.append("\(group.rawValue) · \(list ?? "No response")")
        }
        if let frame = freezeFrame {
            lines.append("Freeze frame · \(frame.code)")
            for metric in Metric.sensors {
                guard let value = frame.values[metric] else { continue }
                lines.append(
                    "\(metric.name) · \(metric.format(value, units)) \(metric.unit(units))")
            }
        } else if requestedFrame {
            lines.append("No freeze frame returned")
        }
        return lines.joined(separator: "\n")
    }
}
