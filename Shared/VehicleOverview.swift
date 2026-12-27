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
                HStack(spacing: 10) {
                    Image(systemName: "car.side.fill")
                        .font(.title2)
                        .foregroundStyle(.blue)
                        .widgetAccentable()
                    Text(snapshot.name).font(.headline)
                    Spacer(minLength: 2)
                    Text(.currentDate, format: .reference(to: snapshot.date, maxFieldCount: 1))
                        .foregroundStyle(.secondary).font(.caption)
                }
                Spacer(minLength: 0)
                HStack {
                    hero(snapshot)
                    Spacer(minLength: 4)
                    if let fuel = snapshot.fuelPercent {
                        Gauge(value: fuel, in: 0...100) {
                            Image(systemName: "fuelpump.fill")
                        } currentValueLabel: {
                            Text(fuel / 100, format: .percent.precision(.fractionLength(0)))
                        }
                        .gaugeStyle(.accessoryCircular)
                        .tint(.blue)
                        .widgetAccentable()
                        .accessibilityLabel("Fuel level")
                    }
                }
                Spacer(minLength: 0)
                Divider()
                if snapshot.range != nil, let distance = snapshot.distance {
                    row("Trip distance", "road.lanes", "\(distance) \(snapshot.distanceUnit)")
                }
                if let economy = snapshot.economy {
                    row("Avg. economy", "fuelpump", economy)
                }
                if snapshot.range == nil || snapshot.economy == nil,
                    snapshot.distance != nil, let voltage = snapshot.voltage
                {
                    row("Module voltage", "bolt", voltage)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: "engine.combustion.fill")
                        .foregroundStyle(snapshot.checkEngine == true ? Color.orange : .secondary)
                    Text(
                        snapshot.checkEngine.map {
                            $0 ? "Check engine light on" : "Check engine light off"
                        }
                            ?? "Engine light unavailable")
                }
                .font(.subheadline.weight(.medium))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .privacySensitive()
        } else {
            DisconnectedWidgetView()
        }
    }

    private func hero(_ snapshot: VehicleSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let value = snapshot.range ?? snapshot.distance {
                Text(snapshot.range == nil ? "Trip distance" : "Estimated range")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(value).font(.system(size: 50, weight: .semibold, design: .rounded))
                    Text(snapshot.distanceUnit).font(.title3.weight(.medium)).foregroundStyle(
                        .secondary)
                }
            } else if let voltage = snapshot.voltage {
                Text("Module voltage").font(.subheadline).foregroundStyle(.secondary)
                Text(voltage).font(.system(.largeTitle, design: .rounded, weight: .semibold))
            } else {
                Text("Last connection").font(.subheadline).foregroundStyle(.secondary)
                Text(snapshot.date, style: .time).font(.title.bold())
            }
        }
    }

    private func row(_ title: String, _ symbol: String, _ value: String) -> some View {
        HStack {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 22)
            Text(title)
            Spacer(minLength: 2)
            Text(value).fontWeight(.semibold)
        }
        .font(.subheadline)
    }
}
