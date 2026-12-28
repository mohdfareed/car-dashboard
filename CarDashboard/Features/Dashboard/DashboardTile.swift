import SwiftUI

struct DashboardTile: View {
    static let largeHeightRatio = Instrument.heightRatio

    @Environment(VehicleSession.self) private var session
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .subheadline) private var symbolSize: CGFloat = 20
    let widget: DashboardWidget
    let large: Bool
    let action: () -> Void

    private var metric: Metric { widget.metric }
    private var title: String {
        if large { return metric.name }
        switch metric {
        case .transmissionTemperature: return "ATF temp"
        case .gear: return "Gear"
        case .tirePressure: return "Tires"
        default: return metric.name
        }
    }

    var body: some View {
        let units = session.units
        let value = session.readings[metric]?.value
        Button(action: action) {
            tile(value: value, units: units)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(metric.name)
        .accessibilityValue(accessibleValue(value, units: units))
        .accessibilityIdentifier("widget.\(metric.rawValue)")
    }

    @ViewBuilder
    private func tile(value: Double?, units: DisplayUnits) -> some View {
        let color = session.preferences.color
        if large, case .gauge = widget {
            Instrument(metric: metric, value: value, units: units, color: color)
        } else {
            VStack(alignment: .leading, spacing: large ? 8 : 5) {
                HStack(spacing: 6) {
                    Image(systemName: metric.symbol)
                        .foregroundStyle(scheme == .dark ? color.highlight : color.tint)
                        .frame(
                            width: symbolSize * 1.2, height: large ? symbolSize * 1.2 : symbolSize)
                    Text(title)
                    if widget == .tires {
                        Spacer(minLength: 0)
                        Text(metric.unit(units))
                    }
                }
                .font(large ? .title3.weight(.medium) : .subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)

                Group {
                    switch widget {
                    case .gear:
                        GearDisplay(gear: session.gear, color: color.tint, large: large)
                    case .tires:
                        TireTile(large: large)
                    case .gauge, .calculation:
                        NumericTile(metric: metric, value: value, large: large)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .padding(.horizontal, 14)
            .padding(.vertical, large ? 16 : 12)
            .background(
                Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 23)
            )
        }
    }

    private func accessibleValue(_ value: Double?, units: DisplayUnits) -> String {
        if metric == .gear { return session.gear?.name ?? "Unavailable" }
        if metric == .tirePressure {
            guard let sample = session.displayedTires else { return "Unavailable" }
            return sample.summary(psi: units.usesPSI) + ", " + sample.date.formatted()
        }
        return value == nil ? "Unavailable" : metric.format(value, units, includingUnit: true)
    }
}

private struct NumericTile: View {
    @Environment(VehicleSession.self) private var session
    let metric: Metric
    let value: Double?
    let large: Bool

    var body: some View {
        let units = session.units
        let color = session.preferences.color
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                AnimatedValue(metric.dashboardValue(value, units), value: value)
                    .font(
                        large
                            ? .system(size: 76, weight: .semibold, design: .rounded)
                            : .system(.largeTitle, design: .rounded, weight: .semibold)
                    )
                    .monospacedDigit()
                if !metric.usesFuelPrice && !metric.unit(units).isEmpty {
                    Text(metric.unit(units))
                        .font(.system(large ? .title : .headline, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            .minimumScaleFactor(0.45)
            .frame(maxHeight: large ? .infinity : nil)
            if !large { Spacer(minLength: 0) }
            if !metric.isCalculated {
                GaugeBar(metric: metric, value: value, units: units, color: color)
            } else if value == nil {
                Text(placeholder).font(.caption).foregroundStyle(.secondary)
            } else if metric.usesFuelLevel, let fuel = session.readings[.fuel]?.value {
                if large {
                    Label {
                        AnimatedValue("\(Metric.fuel.format(fuel, units))% remaining", value: fuel)
                    } icon: {
                        Image(systemName: "fuelpump.fill")
                    }
                    .padding(.bottom, 8)
                }
                ProgressView(value: fuel, total: 100).tint(color.tint)
                    .accessibilityLabel("Fuel level")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var placeholder: String {
        if !session.supported.contains(metric) { return "Unavailable" }
        if metric.usesFuelPrice && session.preferences.effectivePricePerLiter == nil {
            return session.preferences.localPricing == nil ? "Set a fuel price" : "No local price"
        }
        return metric == .estimatedRange ? "Estimating…" : "Waiting for data…"
    }
}
