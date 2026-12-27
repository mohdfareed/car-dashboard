import SwiftUI

struct DiagnosticsView: View {
    @Environment(VehicleSession.self) private var session
    @State private var search = ""
    @State private var supportedOnly = true

    private var results: [Metric] {
        Metric.allCases.filter { metric in
            (!metric.isToyota || session.vehicle == .camry)
                && (!metric.isCalculated || session.supported.contains(metric))
                && (!supportedOnly || session.state != .live || session.supported.contains(metric)
                    || metric == .tirePressure)
                && (search.isEmpty || metric.name.localizedCaseInsensitiveContains(search)
                    || metric.definition.category.rawValue.localizedCaseInsensitiveContains(search)
                    || metric.unit(session.preferences.units).localizedCaseInsensitiveContains(
                        search))
        }
    }

    var body: some View {
        let readings = results
        let showWarnings =
            session.vehicle == .camry
            && (search.isEmpty
                || "Warning lights ABS brake slip traction control airbags SRS"
                    .localizedCaseInsensitiveContains(search))
        let extra = session.additional.filter {
            search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
        }
        NavigationStack {
            List {
                if search.isEmpty {
                    Section {
                        NavigationLink {
                            TroubleCodesView()
                        } label: {
                            HStack {
                                Label {
                                    Text("Trouble Codes")
                                } icon: {
                                    Image(systemName: "engine.combustion.fill")
                                        .foregroundStyle(
                                            session.diagnostics.readiness?.checkEngine == true
                                                ? Color.orange : .accentColor)
                                }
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
                        .accessibilityIdentifier("emissionsReadiness")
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
                    if !metrics.isEmpty || (category == .toyota && showWarnings) {
                        Section(category.rawValue) {
                            ForEach(metrics) { metric in
                                NavigationLink {
                                    ReadingDetail(metric: metric)
                                } label: {
                                    ReadingRow(metric: metric)
                                }
                                .accessibilityIdentifier("reading.\(metric.rawValue)")
                            }
                            if category == .toyota && showWarnings {
                                NavigationLink {
                                    WarningLightsView()
                                } label: {
                                    Label {
                                        Text("Warning Lights")
                                    } icon: {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .foregroundStyle(
                                                session.warningLights?.active == true
                                                    ? Color.orange : .accentColor)
                                    }
                                }
                                .accessibilityIdentifier("warningLights")
                            }
                        }
                    }
                }
                if !extra.isEmpty {
                    Section("Other Readings") {
                        ForEach(extra) { parameter in
                            LabeledContent(parameter.name, value: parameter.value ?? "—")
                        }
                    }
                }
            }
            .navigationTitle("Diagnostics")
            .onAppear { session.showingDiagnostics = true }
            .onDisappear { session.showingDiagnostics = false }
            .searchable(text: $search, prompt: "Search readings")
            .overlay {
                if readings.isEmpty && extra.isEmpty && !showWarnings && !search.isEmpty {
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
            if metric == .gear {
                Text(session.gear?.name ?? "—")
            } else if metric == .tirePressure {
                if let tires = session.tires {
                    Text(.currentDate, format: .reference(to: tires.date, maxFieldCount: 1))
                } else {
                    Text(session.tireScan == .reading ? "Reading…" : "—")
                }
            } else {
                AnimatedValue(metric.format(value, units, includingUnit: true), value: value)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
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
