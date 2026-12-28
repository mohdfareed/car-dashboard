import SwiftUI

extension Metric {
    var tileDetails: [Metric] {
        switch self {
        case .runTime: [.rpm, .coolant]
        case .warmups: [.sinceClear, .sinceClearTime]
        case .tripDistance: [.tripCost, .tripFuel]
        case .tripCost: [.tripFuel]
        case .tripFuel: [.economy, .tripCost]
        case .sinceClear: [.sinceClearTime, .warmups]
        case .milDistance: [.milTime]
        case .sinceClearTime: [.warmups]
        case .estimatedRange: [.fuelRemaining, .fillCost]
        case .fuelRemaining: [.estimatedRange, .fillCost]
        case .fillCost: [.estimatedRange, .fuelRemaining]
        default: []
        }
    }
}

struct SummaryTile: View {
    @Environment(VehicleSession.self) private var session
    let widget: DashboardWidget
    let large: Bool
    let level: ReadingLevel

    var body: some View {
        let primary = widget.preferredMetric(in: session)
        let value = session.readings[primary]?.value
        let details = primary.tileDetails
        VStack(alignment: .leading, spacing: 0) {
            TileValue(metric: primary, large: large, level: level)
                .frame(maxHeight: large ? .infinity : nil)
            if !large { Spacer(minLength: 0) }
            if primary.usesFuelLevel {
                if value == nil {
                    Text(placeholder(primary)).font(.caption).foregroundStyle(.secondary)
                } else if let fuel = session.readings[.fuel]?.value {
                    fuelBar(fuel)
                }
            }
            if large {
                let available = details.filter(session.supported.contains)
                if !available.isEmpty {
                    Divider().padding(.vertical, 9)
                    HStack(spacing: 12) {
                        ForEach(available) { reading in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(widget.label(for: reading)).font(.subheadline).foregroundStyle(
                                    .secondary)
                                detailValue(reading)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            } else if let other = details.first, !primary.usesFuelLevel {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if session.readings[other]?.value != nil {
                        Text(widget.label(for: other)).font(.caption).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    detailValue(other)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fuelBar(_ fuel: Double) -> some View {
        let status = session.readingLevel(.fuel)
        return HStack(spacing: 7) {
            GaugeBar(
                metric: .fuel, value: fuel, units: session.units, color: session.preferences.color,
                limits: session.limits(for: .fuel), level: status)
            AnimatedValue(
                (fuel / 100).formatted(.percent.precision(.fractionLength(0))), value: fuel
            )
            .font(.system(large ? .headline : .caption, design: .rounded, weight: .semibold))
            .foregroundStyle(status.color ?? .secondary)
            .monospacedDigit()
            .fixedSize()
        }
        .accessibilityLabel("Fuel level")
    }

    @ViewBuilder private func detailValue(_ metric: Metric) -> some View {
        if let value = session.readings[metric]?.value {
            AnimatedValue(detailText(metric, value), value: value)
                .font(.system(large ? .title3 : .subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(session.readingLevel(metric).color ?? .primary)
                .monospacedDigit()
        } else {
            Text(placeholder(metric)).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func detailText(_ metric: Metric, _ value: Double) -> String {
        if metric == .milTime || metric == .sinceClearTime {
            return Duration.seconds(value * 60).formatted(
                .units(allowed: [.hours, .minutes], width: .narrow))
        }
        if metric == .rpm {
            return "\(metric.dashboardValue(value, session.units)) rpm"
        }
        return metric.format(value, session.units, includingUnit: true)
    }

    private func placeholder(_ metric: Metric) -> String {
        if !session.supported.contains(metric) { return "Unavailable" }
        if metric.usesFuelPrice && session.preferences.effectivePricePerLiter == nil {
            return session.preferences.localPricing == nil ? "Set fuel price" : "No local price"
        }
        return metric == .estimatedRange ? "Estimating…" : "Waiting for data…"
    }
}

/// Compare the two engine banks on the same scale, with a dash for a missing bank.
struct BankTile: View {
    @Environment(VehicleSession.self) private var session
    let widget: DashboardWidget
    let large: Bool

    var body: some View {
        VStack(spacing: large ? 12 : 2) {
            ForEach(widget.metrics) { metric in
                let value = session.readings[metric]?.value
                VStack(spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(widget.label(for: metric))
                            .font(large ? .headline : .caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        AnimatedValue(
                            metric.format(value, session.units, includingUnit: true), value: value
                        )
                        .monospacedDigit()
                        .font(
                            .system(large ? .title : .headline, design: .rounded, weight: .semibold)
                        )
                    }
                    if large {
                        GaugeBar(
                            metric: metric, value: value, units: session.units,
                            color: session.preferences.color)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }
}
