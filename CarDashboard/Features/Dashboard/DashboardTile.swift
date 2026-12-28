import SwiftUI

extension DashboardWidget {
    func preferredMetric(in session: VehicleSession) -> Metric {
        metrics.first(where: session.supported.contains) ?? metric
    }

    var name: String {
        switch metric {
        case .tripDistance: "Trip"
        case .shortTrim1: "Short fuel trim"
        case .longTrim1: "Long fuel trim"
        case .oxygen1: "O₂ voltage"
        case .lambda1: "Air–fuel ratio"
        case .catalyst1: "Catalyst"
        case .sinceClear: "Since clear"
        case .milDistance: "Check engine history"
        default: metric.name
        }
    }

    var isBankPair: Bool {
        switch metric {
        case .shortTrim1, .longTrim1, .oxygen1, .lambda1, .catalyst1: true
        default: false
        }
    }

    func label(for reading: Metric) -> String {
        if isBankPair { return reading == metric ? "Bank 1" : "Bank 2" }
        switch reading {
        case .tripDistance, .sinceClear, .milDistance: return "Distance"
        case .tripFuel: return "Fuel used"
        case .tripCost: return "Cost"
        case .sinceClearTime, .milTime: return "Run time"
        case .economy: return "Average"
        case .fuelRemaining: return "Fuel left"
        case .estimatedRange: return "Range"
        case .warmups: return "Warm-ups"
        case .rpm: return "Engine"
        default: return reading.name
        }
    }

    var compactName: String {
        switch metric {
        case .transmissionTemperature: "ATF temp"
        case .gear: "Gear"
        case .tirePressure: "Tires"
        case .estimatedRange: "Est. range"
        case .fuelRemaining: "Fuel left"
        case .runTime: "Run time"
        case .pedal: "Pedal D"
        case .vaporPressure: "Vapor pressure"
        case .manifold: "Manifold"
        case .barometric: "Barometric"
        case .relativeThrottle: "Rel. throttle"
        case .commandedRatio: "Target ratio"
        case .warmups: "Warm-ups"
        case .milDistance: "Engine light"
        default: name
        }
    }
}

struct DashboardTile: View {
    static let largeHeightRatio = Instrument.heightRatio

    @Environment(VehicleSession.self) private var session
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .subheadline) private var symbolSize: CGFloat = 20
    let widget: DashboardWidget
    let large: Bool
    let action: () -> Void

    private var metric: Metric { widget.metric }

    var body: some View {
        let level = session.readingLevel(metric)
        Button(action: action) {
            tile(level)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(widget.name)
        .accessibilityValue(accessibleValue(level))
        .accessibilityIdentifier("widget.\(metric.rawValue)")
    }

    @ViewBuilder
    private func tile(_ level: ReadingLevel) -> some View {
        let color = session.preferences.color
        let units = session.units
        let value = session.readings[metric]?.value
        if large, case .gauge = widget {
            Instrument(
                metric: metric, value: value, units: units, color: color,
                limits: session.limits(for: metric), level: level)
        } else {
            VStack(alignment: .leading, spacing: large ? 8 : 5) {
                HStack(spacing: 6) {
                    Image(
                        systemName: level == .normal
                            ? metric.symbol : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(
                        level.color ?? (scheme == .dark ? color.highlight : color.tint)
                    )
                    .frame(width: symbolSize * 1.2, height: large ? symbolSize * 1.2 : symbolSize)
                    Text(large ? widget.name : widget.compactName)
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
                    case .gauge:
                        VStack(alignment: .leading, spacing: 0) {
                            TileValue(metric: metric, large: false, level: level)
                            Spacer(minLength: 0)
                            GaugeBar(
                                metric: metric, value: value, units: units, color: color,
                                limits: session.limits(for: metric), level: level)
                        }
                    case .pair where widget.isBankPair:
                        BankTile(widget: widget, large: large)
                    case .pair, .calculation, .counter:
                        SummaryTile(widget: widget, large: large, level: level)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .padding(.horizontal, 14)
            .padding(.vertical, large ? 16 : 12)
            .background(
                Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 23))
        }
    }

    private func accessibleValue(_ level: ReadingLevel) -> String {
        let prefix = level == .normal ? "" : level == .critical ? "Warning, " : "Caution, "
        if metric == .gear { return session.gear?.name ?? "Unavailable" }
        if metric == .tirePressure {
            guard let sample = session.displayedTires else { return "Unavailable" }
            return prefix + sample.summary(psi: session.units.usesPSI) + ", "
                + sample.date.formatted()
        }
        let main = widget.preferredMetric(in: session)
        var readings = widget.isBankPair ? widget.metrics : [main]
        if large {
            readings += main.tileDetails.filter(session.supported.contains)
        } else if !main.usesFuelLevel, let other = main.tileDetails.first {
            readings.append(other)
        }
        if main.usesFuelLevel, session.readings[.fuel]?.value != nil { readings.append(.fuel) }
        let spoken = readings.map { reading in
            let value = session.readings[reading]?.value
            let text =
                value == nil
                ? "Unavailable" : reading.format(value, session.units, includingUnit: true)
            return readings.count == 1 ? text : "\(widget.label(for: reading)) \(text)"
        }.joined(separator: ", ")
        return prefix + spoken
    }
}

struct TileValue: View {
    @Environment(VehicleSession.self) private var session
    let metric: Metric
    let large: Bool
    let level: ReadingLevel

    var body: some View {
        let value = session.readings[metric]?.value
        let units = session.units
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            AnimatedValue(metric.dashboardValue(value, units), value: value)
                .font(
                    large
                        ? .system(size: 72, weight: .semibold, design: .rounded)
                        : .system(.largeTitle, design: .rounded, weight: .semibold)
                )
                .monospacedDigit()
                .foregroundStyle(level.color ?? .primary)
            if metric != .runTime && !metric.usesFuelPrice && !metric.unit(units).isEmpty {
                Text(metric.unit(units))
                    .font(.system(large ? .title : .headline, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .minimumScaleFactor(0.45)
    }
}
