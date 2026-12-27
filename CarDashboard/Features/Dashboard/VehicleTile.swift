import SwiftUI

struct VehicleTile: View {
    @Environment(VehicleSession.self) private var session
    let metric: Metric
    let large: Bool

    var body: some View {
        let units = session.units
        let tint = session.preferences.color.tint
        VStack(alignment: .leading, spacing: large ? 14 : 6) {
            HStack(spacing: 6) {
                Image(systemName: metric.symbol).foregroundStyle(tint)
                Text(large ? metric.name : (metric == .gear ? "Gear" : "Tires"))
                if metric == .tirePressure {
                    Spacer(minLength: 0)
                    Text(units.usesPSI ? "psi" : "kPa")
                }
            }
            .foregroundStyle(.secondary)
            .font(large ? .title3.weight(.medium) : .subheadline.weight(.medium))
            if metric == .gear {
                GearDisplay(gear: session.gear, color: tint, large: large)
            } else if let tires = session.displayedTires {
                TireDiagram(sample: tires, units: units, compact: !large, color: tint)
                    .frame(height: large ? nil : 48)
                HStack(spacing: 4) {
                    if session.tires == nil { Text("Saved") }
                    Text(.currentDate, format: .reference(to: tires.date, maxFieldCount: 1))
                }
                .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(session.tireScan == .reading ? "Reading…" : "No reading")
                    .font(.headline).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, large ? 22 : 14)
        .padding(.vertical, large ? 20 : 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 23))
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
