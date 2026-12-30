import Charts
import SwiftUI

struct ReadingDetail: View {
    @State private var metric: Metric
    @State private var confirmingReset = false
    @Environment(VehicleSession.self) private var session

    init(metric: Metric) {
        _metric = State(initialValue: metric)
    }

    var body: some View {
        let units = session.units
        let reading = session.readings[metric]
        let widget = DashboardWidget(metric)
        let selected = session.preferences.widgets.contains(widget)
        let level = session.readingLevel(metric)
        List {
            if case .pair = widget {
                Picker(widget.name, selection: $metric) {
                    ForEach(widget.metrics) { item in
                        Text(widget.label(for: item)).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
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
                    Text("Shows the selector position, such as Park or Drive.")
                }
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline) {
                            AnimatedValue(
                                metric.format(reading?.value, units), value: reading?.value
                            )
                            .font(.system(size: 56, weight: .semibold, design: .rounded))
                            .foregroundStyle(level.color ?? .primary)
                            .monospacedDigit()
                            if !metric.usesFuelPrice {
                                Text(metric.unit(units))
                                    .font(.title3.weight(.medium)).foregroundStyle(.secondary)
                            }
                            if let color = level.color {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(color)
                                    .accessibilityLabel(level == .critical ? "Warning" : "Caution")
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        if let reading, reading.value != nil, !session.viewingSaved {
                            HistoryChart(
                                samples: reading.history, metric: metric, units: units,
                                tint: session.preferences.color.tint, level: level)
                        } else if reading?.value == nil {
                            Text(
                                session.state == .live && !session.supported.contains(metric)
                                    ? "This reading isn’t supported by the connected engine computer."
                                    : metric.usesFuelPrice
                                        && session.preferences.effectivePricePerLiter == nil
                                        ? "Check Fuel Price in Settings."
                                        : metric.usesFuelLevel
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
            if !session.viewingSaved, let samples = reading?.history, !samples.isEmpty {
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
            } footer: {
                if case .pair = widget {
                    Text("These readings share the \(widget.name) tile.")
                }
            }
            Section {
                if metric.isCalculated {
                    if metric == .estimatedRange, reading?.value != nil {
                        LabeledContent("Based on", value: session.rangeBasis.rawValue)
                    }
                    Text(session.calculationDescription(metric))
                    if !session.viewingSaved && !metric.usesFuelLevel {
                        Button("Reset Trip") { confirmingReset = true }
                            .confirmationDialog(
                                "Reset all trip measurements?", isPresented: $confirmingReset
                            ) {
                                Button("Reset Trip", role: .destructive) { session.resetTrip() }
                            }
                    }
                }
                if let updated = reading?.updatedAt {
                    LabeledContent("Last update") {
                        Text(updated, format: .dateTime.month().day().hour().minute())
                    }
                }
            }
        }
        .navigationTitle(metric.name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: metric, initial: true) { session.focusedMetric = metric }
        .onDisappear { if session.focusedMetric == metric { session.focusedMetric = nil } }
    }
}

private struct HistoryChart: View {
    let samples: [Sample]
    let metric: Metric
    let units: DisplayUnits
    let tint: Color
    let level: ReadingLevel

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
                    .foregroundStyle(level.color ?? tint)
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
