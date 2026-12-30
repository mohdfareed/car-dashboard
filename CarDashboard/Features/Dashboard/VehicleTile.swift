import SwiftUI

struct TireTile: View {
    @Environment(VehicleSession.self) private var session
    let large: Bool

    var body: some View {
        if let tires = session.displayedTires {
            VStack(alignment: .leading, spacing: large ? 8 : 2) {
                TireDiagram(
                    sample: tires, units: session.units, compact: !large,
                    color: session.preferences.color.tint, lowLimit: session.alerts.pressureKPa
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 4) {
                    if session.tires == nil && !session.viewingSaved { Text("Saved") }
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
        VStack(spacing: large ? 4 : 0) {
            if large {
                Text(gear?.rawValue ?? "—")
                    .font(.system(size: 88, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .foregroundStyle(color)
                    .frame(maxHeight: .infinity)
                    .contentTransition(.opacity)
            }
            Text(gear?.name ?? "Unavailable")
                .font(.system(large ? .title2 : .headline, design: .rounded, weight: .semibold))
                .frame(maxHeight: large ? nil : .infinity)
                .contentTransition(.opacity)
            HStack(spacing: 2) {
                ForEach(GearSelector.allCases, id: \.self) { position in
                    Text(position.rawValue)
                        .font(
                            .system(
                                large ? .title2 : .headline, design: .rounded, weight: .semibold)
                        )
                        .frame(maxWidth: .infinity, minHeight: large ? 36 : 28)
                        .foregroundStyle(position == gear ? color : .secondary)
                        .background(position == gear ? color.opacity(0.16) : .clear, in: .capsule)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .padding(.top, large ? 4 : 0)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: gear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(gear?.name ?? "Unavailable")
    }
}
