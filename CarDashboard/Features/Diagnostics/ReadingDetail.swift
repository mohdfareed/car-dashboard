import Charts
import SwiftUI

struct ReadingDetail: View {
    let metric: Metric
    @State private var confirmingReset = false
    @Environment(VehicleSession.self) private var session

    var body: some View {
        let units = session.preferences.units
        let reading = session.readings[metric]
        let widget = DashboardWidget(metric)
        let selected = session.preferences.widgets.contains(widget)
        List {
            if metric == .tirePressure {
                TireDetails()
            } else if metric == .gear {
                Section {
                    GearDisplay(
                        gear: session.gear, color: session.preferences.color.tint, large: true
                    )
                    .frame(height: 226)
                } header: {
                    SourceLabel().textCase(nil)
                } footer: {
                    Text("Shows the selector position. Drive can use any of the six forward gears.")
                }
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline) {
                            AnimatedValue(
                                metric.format(reading?.value, units), value: reading?.value
                            )
                            .font(.system(size: 56, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            if metric != .tripCost {
                                Text(metric.unit(units))
                                    .font(.title3.weight(.medium)).foregroundStyle(.secondary)
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        if let reading, reading.value != nil {
                            HistoryChart(
                                samples: reading.history, metric: metric, units: units,
                                tint: session.preferences.color.tint)
                        } else {
                            Text(
                                session.state == .live && !session.supported.contains(metric)
                                    ? "This reading isn’t supported by the connected engine computer."
                                    : metric == .tripCost
                                        && session.preferences.pricePerLiter == nil
                                        ? "Enter a fuel price in Settings."
                                        : metric == .estimatedRange
                                            ? "Waiting for the fuel level."
                                            : metric == .economy
                                                ? "Waiting for enough trip data."
                                                : "No current reading."
                            )
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                } header: {
                    SourceLabel().textCase(nil)
                }
            }
            if let samples = reading?.history, !samples.isEmpty {
                Section("Last minute") {
                    let low = samples.map(\.value).min()
                    let high = samples.map(\.value).max()
                    LabeledContent("Minimum") {
                        AnimatedValue(metric.format(low, units), value: low)
                    }
                    LabeledContent("Maximum") {
                        AnimatedValue(metric.format(high, units), value: high)
                    }
                }
                .monospacedDigit()
            }
            Section {
                if session.preferences.widgets.first != widget {
                    Button("Make Main Tile", systemImage: "gauge.with.needle") {
                        session.preferences.widgets =
                            [widget] + session.preferences.widgets.filter { $0 != widget }
                    }
                }
                Button(
                    selected ? "Remove from Dashboard" : "Add to Dashboard",
                    systemImage: selected ? "minus.circle" : "plus.circle"
                ) {
                    session.preferences.toggle(metric)
                }
                .disabled(selected && session.preferences.widgets.count == 1)
                .accessibilityIdentifier("toggleWidget")
            }
            Section {
                if metric.isCalculated {
                    if metric == .estimatedRange, reading?.value != nil {
                        LabeledContent("Based on", value: session.rangeBasis.rawValue)
                    }
                    Text(session.calculationDescription(metric))
                    if metric != .fuelRemaining && metric != .estimatedRange {
                        Button("Reset Trip") { confirmingReset = true }
                            .confirmationDialog(
                                "Reset all trip measurements?", isPresented: $confirmingReset
                            ) {
                                Button("Reset Trip", role: .destructive) { session.resetTrip() }
                            }
                    }
                }
                if let updated = reading?.updatedAt {
                    LabeledContent("Last update") { Text(updated, style: .time) }
                }
            }
        }
        .navigationTitle(metric.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { session.focusedMetric = metric }
        .onDisappear { if session.focusedMetric == metric { session.focusedMetric = nil } }
    }
}

private struct HistoryChart: View {
    let samples: [Sample]
    let metric: Metric
    let units: UnitSystem
    let tint: Color

    var body: some View {
        let last = samples.last?.date ?? .now
        let values = samples.map { metric.convert($0.value, units) }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let padding = max(0.01, max((high - low) * 0.12, abs(high) * 0.02))
        Chart(samples) { sample in
            let x = PlottableValue.value("Time", sample.date)
            let y = PlottableValue.value(metric.name, metric.convert(sample.value, units))
            LineMark(x: x, y: y)
                .lineStyle(.init(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            if sample.date == last {
                PointMark(x: x, y: y)
            }
        }
        .chartXScale(domain: last.addingTimeInterval(-60)...last)
        .chartYScale(domain: (low - padding)...(high + padding))
        .chartXAxis {
            AxisMarks(values: .stride(by: .second, count: 15)) {
                AxisGridLine()
                AxisValueLabel(format: .dateTime.minute().second())
            }
        }
        .foregroundStyle(tint)
        .frame(height: 175)
    }
}
