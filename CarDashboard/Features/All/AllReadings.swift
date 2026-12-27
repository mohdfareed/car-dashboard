import SwiftUI

struct AllReadings: View {
    @Environment(VehicleSession.self) private var session
    @State private var search = ""
    @State private var supportedOnly = true

    private var results: [Metric] {
        Metric.allCases.filter { metric in
            (!metric.isCalculated || session.supported.contains(metric))
                && (!supportedOnly || session.state != .live || session.supported.contains(metric))
                && (search.isEmpty || metric.name.localizedCaseInsensitiveContains(search)
                    || metric.definition.category.rawValue.localizedCaseInsensitiveContains(search)
                    || metric.pidText.localizedCaseInsensitiveContains(search)
                    || metric.unit(session.preferences.units).localizedCaseInsensitiveContains(
                        search))
        }
    }

    var body: some View {
        let readings = results
        let extra = session.additional.filter {
            search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
                || $0.request.localizedCaseInsensitiveContains(search)
        }
        NavigationStack {
            List {
                if search.isEmpty {
                    Section {
                        NavigationLink {
                            DiagnosticView()
                        } label: {
                            HStack {
                                Label("Trouble Codes", systemImage: "engine.combustion.fill")
                                    .foregroundStyle(
                                        session.diagnostics.readiness?.checkEngine == true
                                            ? Color.orange : .primary)
                                Spacer()
                                if let count = session.diagnostics.codeCount {
                                    AnimatedValue(count.formatted(), value: Double(count))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("troubleCodes")
                        NavigationLink {
                            ReadinessView()
                        } label: {
                            Label("Emissions Readiness", systemImage: "checklist")
                        }
                    } header: {
                        SourceLabel().textCase(nil)
                    } footer: {
                        if session.state == .offline {
                            Text(
                                "Connect an adapter or tap Try Simulation on the dashboard to see readings."
                            )
                        } else if session.state == .live {
                            Text(
                                "\(session.supported.count + session.additional.count) readings available."
                            )
                        }
                    }
                }
                ForEach(Category.allCases, id: \.self) { category in
                    let metrics = readings.filter { $0.definition.category == category }
                    if !metrics.isEmpty {
                        Section(category.rawValue) {
                            ForEach(metrics) { metric in
                                NavigationLink {
                                    ReadingDetail(metric: metric)
                                } label: {
                                    ReadingRow(metric: metric)
                                }
                                .accessibilityIdentifier("reading.\(metric.rawValue)")
                            }
                        }
                    }
                }
                if !extra.isEmpty {
                    Section {
                        ForEach(extra) { parameter in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(parameter.name)
                                    Spacer()
                                    Text(parameter.request)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Text(parameter.value ?? "—")
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } header: {
                        Text("Other Parameters")
                    } footer: {
                        Text("Parameters without a decoder show the response bytes in hexadecimal.")
                    }
                }
            }
            .navigationTitle("All")
            .onAppear { session.showingAll = true }
            .onDisappear { session.showingAll = false }
            .searchable(text: $search, prompt: "Search readings or PIDs")
            .overlay {
                if readings.isEmpty && extra.isEmpty && !search.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .toolbar {
                if session.state == .live {
                    Menu("Filter", systemImage: "line.3.horizontal.decrease") {
                        Toggle("Supported Only", isOn: $supportedOnly)
                    }
                }
            }
        }
    }
}

private struct ReadingRow: View {
    @Environment(VehicleSession.self) private var session
    let metric: Metric

    var body: some View {
        let units = session.preferences.units
        let value = session.readings[metric]?.value
        LabeledContent {
            AnimatedValue(metric.format(value, units, includingUnit: true), value: value)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } label: {
            Label {
                VStack(alignment: .leading) {
                    Text(metric.name)
                    if session.usesAirFlow && metric.usesFuelRate {
                        Text("Airflow estimate").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: metric.symbol)
            }
        }
    }
}

extension Metric {
    var pidText: String {
        guard let pid = OBD.parameters.first(where: { $0.metric == self })?.pid else { return "" }
        return OBD.Request.current(pid).text
    }
}
