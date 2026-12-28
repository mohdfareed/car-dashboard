import SwiftUI

struct DiagnosticsView: View {
    @Environment(VehicleSession.self) private var session
    @State private var search = ""
    @State private var supportedOnly = true

    private var results: [Metric] {
        Metric.allCases.filter { metric in
            session.offers(metric)
                && (!supportedOnly || session.state != .live || session.supported.contains(metric)
                    || metric == .tirePressure)
                && (search.isEmpty || metric.name.localizedCaseInsensitiveContains(search)
                    || metric.definition.category.title(for: session.vehicle)
                        .localizedCaseInsensitiveContains(search)
                    || metric.unit(session.units).localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        let readings = results
        let showWarnings =
            search.isEmpty
            || "Alarms Warning lights ABS brake slip traction control airbags SRS"
                .localizedCaseInsensitiveContains(search)
            || VehicleAlert.allCases.contains {
                $0.sign.name.localizedCaseInsensitiveContains(search)
            }
        let showMaintenance =
            search.isEmpty || "Maintenance oil change".localizedCaseInsensitiveContains(search)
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
                if showWarnings || showMaintenance {
                    Section {
                        if showWarnings {
                            NavigationLink {
                                WarningLightsView()
                            } label: {
                                Label {
                                    Text("Alarms")
                                } icon: {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(
                                            session.activeWarnings.isEmpty
                                                ? Color.accentColor
                                                : session.activeWarnings.warningLevel.color
                                                    ?? .orange)
                                }
                            }
                            .accessibilityIdentifier("warningLights")
                        }
                        if showMaintenance {
                            NavigationLink {
                                MaintenanceView()
                            } label: {
                                Label("Maintenance", systemImage: "wrench.fill")
                            }
                            .accessibilityIdentifier("maintenance")
                        }
                    }
                }
                ForEach(Category.allCases, id: \.self) { category in
                    let metrics = readings.filter { $0.definition.category == category }
                    if !metrics.isEmpty {
                        Section(category.title(for: session.vehicle)) {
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
                if readings.isEmpty && extra.isEmpty && !showWarnings && !showMaintenance
                    && !search.isEmpty
                {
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
        let units = session.units
        let value = session.readings[metric]?.value
        let level = session.readingLevel(metric)
        LabeledContent {
            if metric == .gear {
                Text(session.gear?.name ?? "—")
            } else if metric == .tirePressure {
                if let tires = session.displayedTires {
                    Text(.currentDate, format: .reference(to: tires.date, maxFieldCount: 1))
                } else {
                    Text(session.tireScan == .reading ? "Reading…" : "—")
                }
            } else {
                AnimatedValue(metric.format(value, units, includingUnit: true), value: value)
                    .monospacedDigit()
                    .foregroundStyle(level.color ?? .secondary)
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
                if let color = level.color {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(color)
                        .accessibilityLabel(level == .critical ? "Warning" : "Caution")
                } else {
                    Image(systemName: metric.symbol)
                }
            }
        }
    }
}
