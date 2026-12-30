import Foundation

nonisolated struct IntegrationReport {
    enum Check: String, CaseIterable {
        case bluetooth = "Bluetooth"
        case setup = "Adapter setup"
        case identification = "Vehicle identification"
        case readings = "Engine readings"
        case level = "Fuel level"
        case fuel = "Fuel use"
        case coolant = "Coolant temperature"
        case engineLight = "Check engine light"
        case codes = "Trouble code scan"
        case selector = "Gear selector"
        case fluid = "Transmission temperature"
        case lamps = "Warning lights"
        case tires = "Tire pressure"
        case background = "Background readings"
    }

    struct Result: Equatable {
        let passed: Bool
        let detail: String
    }

    var checks: [Check: Result] = [:]
    var visit: DiscoveryVisit?
    var steps: [String: Result] = [:]
    var unfinished: String?
    var device = ""
    var lastFailure: String?
    var end: String?
    var features: [FeatureSection]?

    mutating func apply(_ event: TraceEvent) {
        switch event.kind {
        case .start:
            device = event.detail ?? ""
            visit = event.visit
        case .discovery:
            if let passed = event.passed {
                steps[event.name] = Result(passed: passed, detail: event.detail ?? "")
                unfinished = nil
            } else {
                unfinished = event.name
            }
        case .failure: lastFailure = event.name
        case .end:
            end = event.name
            features = event.features
        case .check:
            if let key = Check(rawValue: event.name), let passed = event.passed {
                checks[key] = Result(passed: passed, detail: event.detail ?? "")
            }
        default: break
        }
    }

    static func load(_ url: URL) throws -> Self {
        var report = Self()
        try TraceEvent.read(url) { report.apply($0) }
        return report
    }
}
