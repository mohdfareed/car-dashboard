import SwiftUI

struct TireTile: View {
    @Environment(VehicleSession.self) private var session
    let large: Bool

    var body: some View {
        if let tires = session.displayedTires {
            VStack(alignment: .leading, spacing: large ? 8 : 2) {
                TireDiagram(
                    sample: tires, units: session.units, compact: !large,
                    color: session.preferences.color.tint
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 4) {
                    if session.tires == nil { Text("Saved") }
                    Text(.currentDate, format: .reference(to: tires.date, maxFieldCount: 1))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        } else {
            Text(session.tireScan == .reading ? "Reading…" : "No reading")
                .font(.headline)
        }
    }
}

struct GearDisplay: View {
    let gear: GearSelector?
    let color: Color
    let large: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: large ? 12 : 4) {
            if large {
                Text(gear?.rawValue ?? "—")
                    .font(.system(size: 92, weight: .semibold, design: .rounded))
                    .foregroundStyle(color)
                    .frame(maxHeight: .infinity)
                    .contentTransition(.opacity)
            }
            HStack(spacing: 2) {
                ForEach(GearSelector.allCases, id: \.self) { position in
                    Text(position.rawValue)
                        .font(
                            .system(
                                large ? .title2 : .headline, design: .rounded, weight: .semibold)
                        )
                        .frame(maxWidth: .infinity, minHeight: large ? 40 : 30)
                        .foregroundStyle(position == gear ? color : .secondary)
                        .background(position == gear ? color.opacity(0.16) : .clear, in: .capsule)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            Text(gear?.name ?? "Unavailable").font(large ? .headline : .subheadline)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: gear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(gear?.name ?? "Unavailable")
    }
}
