/// The checklist uses observations, never the presence of a tile or an enabled alarm.
nonisolated enum FeatureStatus: String, Codable {
    case received = "Received"
    case saved = "Saved"
    case simulated = "Simulated"
    case partial = "Partial"
    case waiting = "Waiting"
    case unavailable = "Unavailable"
    case notChecked = "Not checked"
    case noReply = "No reading"
    case price = "Needs price"
    case unverified = "Unverified"
    case needsDrive = "Needs driving"
    case needsPark = "Park to check"
    case configured = "Configured"
    case needsLimit = "Needs limit"
}

/// The saved checklist contains only app-defined feature names and statuses.
nonisolated struct FeatureSection: Codable {
    struct Row: Codable {
        let name: String
        let status: FeatureStatus
    }

    let title: String
    let rows: [Row]

    var completed: Self {
        Self(title, rows.map { ($0.name, $0.status == .waiting ? .notChecked : $0.status) })
    }

    init(_ title: String, _ items: [(String, FeatureStatus)]) {
        self.title = title
        rows = items.map { Row(name: $0.0, status: $0.1) }
    }
}
