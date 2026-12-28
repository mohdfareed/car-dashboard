import SwiftUI
import WidgetKit

struct DisconnectedWidgetView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "car.side.fill")
                .font(.title2)
                .foregroundStyle(.tint)
                .widgetAccentable()
                .accessibilityHidden(true)
            Text("No car connected").font(.headline)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct VehicleOverview: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let snapshot: VehicleSnapshot?

    var body: some View {
        if let snapshot {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if typeSize < .xxxLarge {
                        Image(systemName: "car.side.fill")
                            .foregroundStyle(.tint)
                            .widgetAccentable()
                    }
                    Text(snapshot.name).font(.headline)
                    Spacer(minLength: 8)
                    Text(.currentDate, format: .reference(to: snapshot.date, maxFieldCount: 1))
                        .foregroundStyle(.secondary).font(.caption)
                }
                GeometryReader { area in
                    HStack(spacing: 12) {
                        mainReading(snapshot)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if snapshot.range != nil, let fuel = snapshot.fuelPercent {
                            let diameter = min(area.size.width * 0.42, area.size.height * 0.84)
                            fuelGauge(fuel, diameter: diameter)
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
                let trip = tripSummary(snapshot)
                if snapshot.fillCost != nil || !trip.isEmpty {
                    Divider()
                    VStack(spacing: 8) {
                        if let cost = snapshot.fillCost {
                            detailRow("Est. cost to fill", systemImage: "tag.fill", value: cost)
                        }
                        if !trip.isEmpty {
                            detailRow("Last trip", systemImage: "road.lanes", value: trip)
                        }
                    }
                    .padding(.vertical, 8)
                }
                if !snapshot.signs.isEmpty {
                    Divider()
                    warningRow(snapshot.signs)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .privacySensitive()
        } else {
            DisconnectedWidgetView()
        }
    }

    @ViewBuilder
    private func mainReading(_ snapshot: VehicleSnapshot) -> some View {
        if let range = snapshot.range {
            headline("Estimated range", range, snapshot.distanceUnit)
        } else if let fuel = snapshot.fuelPercent {
            let percent = fuel.formatted(.number.precision(.fractionLength(0)))
            headline("Fuel remaining", percent, "%")
        } else if let distance = snapshot.distance {
            headline("Last trip", distance, snapshot.distanceUnit)
        } else {
            Text("Last connection at \(snapshot.date, style: .time)")
                .font(.headline)
        }
    }

    private func fuelGauge(_ fuel: Double, diameter: CGFloat) -> some View {
        Gauge(value: fuel, in: 0...100) {
            Text("Fuel level")
        } currentValueLabel: {
            VStack(spacing: 0) {
                Image(systemName: "fuelpump.fill")
                    .font(.system(size: 11))
                    .accessibilityHidden(true)
                Text(fuel / 100, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.primary)
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .foregroundStyle(.tint)
        // Scale the symbol and percentage together with the ring.
        .visualEffect { gauge, proxy in
            gauge.scaleEffect(diameter / max(1, proxy.size.width))
        }
        .frame(width: diameter, height: diameter)
        .widgetAccentable()
    }

    private func headline(_ title: LocalizedStringKey, _ value: String, _ unit: String) -> some View
    {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.body.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value)
                    .font(.system(size: 70, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.45)
                Text(unit).font(.title2.weight(.medium)).foregroundStyle(.secondary)
            }
        }
    }

    private func detailRow(_ title: LocalizedStringKey, systemImage: String, value: String)
        -> some View
    {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(title)
            Spacer(minLength: 8)
            Text(value).fontWeight(.semibold)
        }
        .font(.body)
        .accessibilityElement(children: .combine)
    }

    private func tripSummary(_ snapshot: VehicleSnapshot) -> String {
        let distance =
            snapshot.range == nil && snapshot.fuelPercent == nil
            ? nil : snapshot.distance.map { "\($0) \(snapshot.distanceUnit)" }
        return [distance, snapshot.tripCost].compactMap { $0 }.joined(separator: " · ")
    }

    private func warningRow(_ signs: [VehicleWarning]) -> some View {
        Link(destination: VehicleSnapshot.diagnosticsURL) {
            HStack(spacing: 8) {
                ForEach(signs.prefix(5), id: \.name) { sign in
                    Image(systemName: sign.symbol)
                }
                if signs.count == 1 {
                    Text(signs[0].name)
                } else if signs.count > 5 {
                    Text("+\(signs.count - 5)")
                }
                Spacer(minLength: 2)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .font(.headline)
            .foregroundStyle(.orange)
            .padding(.vertical, 4)
        }
        .accessibilityLabel("Last reported warnings: \(signs.map(\.name).joined(separator: ", "))")
    }
}
