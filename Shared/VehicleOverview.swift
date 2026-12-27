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
    let snapshot: VehicleSnapshot?

    var body: some View {
        if let snapshot {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "car.side.fill")
                        .foregroundStyle(.tint)
                        .widgetAccentable()
                    Text(snapshot.name).font(.headline)
                    Spacer(minLength: 2)
                    Text(.currentDate, format: .reference(to: snapshot.date, maxFieldCount: 1))
                        .foregroundStyle(.secondary).font(.caption)
                }
                Spacer(minLength: 0)
                HStack {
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
                    Spacer(minLength: 4)
                    if snapshot.range != nil, let fuel = snapshot.fuelPercent {
                        Gauge(value: fuel, in: 0...100) {
                            Image(systemName: "fuelpump.fill")
                        } currentValueLabel: {
                            Text(fuel / 100, format: .percent.precision(.fractionLength(0)))
                        }
                        .gaugeStyle(.accessoryCircular)
                        .scaleEffect(1.7)
                        .frame(width: 86, height: 86)
                        .widgetAccentable()
                        .accessibilityLabel("Fuel level")
                    }
                }
                Spacer(minLength: 0)
                if let cost = snapshot.fillCost {
                    HStack {
                        Image(systemName: "fuelpump.fill").foregroundStyle(.tint)
                        Text("Est. cost to fill").font(.subheadline.weight(.medium))
                        Spacer(minLength: 2)
                        Text(cost).font(.title3.bold())
                    }
                    .padding(12)
                    .background(.tint.opacity(0.1), in: .rect(cornerRadius: 16))
                }
                let trip = tripSummary(snapshot)
                if !trip.isEmpty {
                    HStack {
                        Image(systemName: "road.lanes").foregroundStyle(.secondary)
                        Text("Last trip")
                        Spacer(minLength: 2)
                        Text(trip).fontWeight(.semibold)
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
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

    private func headline(_ title: LocalizedStringKey, _ value: String, _ unit: String) -> some View
    {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value).font(.system(size: 50, weight: .bold, design: .rounded))
                Text(unit).font(.title3.weight(.medium)).foregroundStyle(.secondary)
            }
        }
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
