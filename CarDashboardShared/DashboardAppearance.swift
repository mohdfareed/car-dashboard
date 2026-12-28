import Foundation
import SwiftUI

extension ReadingLevel {
    var color: Color? {
        switch self {
        case .normal: nil
        case .caution: .orange
        case .critical: .red
        }
    }
}

enum Appearance: String, CaseIterable, Codable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
}

enum DialColor: String, CaseIterable, Codable {
    case blue = "Blue"
    case cyan = "Cyan"
    case teal = "Teal"
    case mint = "Mint"
    case green = "Green"
    case indigo = "Indigo"
    case purple = "Purple"
    case pink = "Pink"
    case red = "Red"
    case orange = "Orange"
}

extension Appearance {
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension DialColor {
    var tint: Color {
        switch self {
        case .blue: .blue
        case .cyan: .cyan
        case .teal: .teal
        case .green: .green
        case .indigo: .indigo
        case .pink: .pink
        case .red: .red
        case .mint: .mint
        case .purple: .purple
        case .orange: .orange
        }
    }
}

struct DashboardAppearance: Codable, Equatable {
    var theme = Appearance.system
    var color = DialColor.blue

    // Keep appearance independent of the last reading, even before the first drive.
    static func load(beside snapshot: URL? = VehicleSnapshot.file) -> Self {
        guard let url = snapshot?.appendingPathExtension("appearance"),
            let data = try? Data(contentsOf: url),
            let saved = try? JSONDecoder().decode(Self.self, from: data)
        else { return Self() }
        return saved
    }

    func save(beside snapshot: URL) throws {
        try FileManager.default.createDirectory(
            at: snapshot.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(
            to: snapshot.appendingPathExtension("appearance"), options: .atomic)
    }
}
