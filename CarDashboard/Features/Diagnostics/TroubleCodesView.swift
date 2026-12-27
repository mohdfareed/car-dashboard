import SwiftUI

struct TroubleCodesView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        let report = session.diagnostics
        List {
            Section {
                LabeledContent(
                    "Check engine light",
                    value: report.readiness.map { $0.checkEngine ? "On" : "Off" } ?? "—")
                if let time = report.scannedAt {
                    LabeledContent("Last scan") { Text(time, style: .time) }
                }
                Button {
                    session.refreshDiagnostics()
                } label: {
                    if session.scanningCodes {
                        HStack {
                            ProgressView()
                            Text("Scanning…")
                        }
                    } else {
                        Label("Read Codes", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(
                    session.scanningCodes
                        || (session.state != .live && session.state != .simulation))
            } header: {
                SourceLabel().textCase(nil)
            } footer: {
                Text(
                    "Read codes from the emissions system. Confirm the cause before replacing parts."
                )
            }
            ForEach(CodeGroup.allCases) { group in
                Section(group.rawValue) {
                    if let codes = report.codes[group] {
                        if codes.isEmpty { Text("No codes reported").foregroundStyle(.secondary) }
                        ForEach(codes, id: \.self) { code in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(code).font(.headline.monospaced()).textSelection(.enabled)
                                Text(
                                    Self.descriptions[code]
                                        ?? "Check the service information for your vehicle."
                                )
                                .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Text(report.scannedAt == nil ? "Not read yet" : "No response")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let frame = report.freezeFrame {
                Section {
                    ForEach(Metric.sensors.filter { frame.values[$0] != nil }) { metric in
                        let units = session.preferences.units
                        LabeledContent(
                            metric.name,
                            value:
                                "\(metric.format(frame.values[metric], units)) \(metric.unit(units))"
                        )
                    }
                    if frame.values.isEmpty { Text("No measurements reported.") }
                } header: {
                    Text("Freeze frame · \(frame.code)")
                } footer: {
                    Text("Conditions saved by the engine computer when the fault occurred.")
                }
            } else if report.requestedFrame {
                Text("No freeze frame returned.").foregroundStyle(.secondary)
            } else if report.codes[.stored]?.isEmpty == false
                || (report.readiness?.storedCount ?? 0) > 0
            {
                Text("Tap Read Codes to request a freeze frame for a stored fault.")
                    .foregroundStyle(.secondary)
            }
            if report.scannedAt != nil {
                Section {
                    NavigationLink("Review Diagnostic Report") {
                        let text = report.summary(
                            vehicle: session.vehicle, source: session.source,
                            units: session.preferences.units)
                        ScrollView {
                            Text(text).textSelection(.enabled)
                                .accessibilityIdentifier("diagnosticSummary")
                                .frame(maxWidth: .infinity, alignment: .leading).padding()
                        }
                        .navigationTitle("Diagnostic Report")
                        .toolbar { ShareLink(item: text) }
                    }
                    .accessibilityIdentifier("diagnosticReport")
                } footer: {
                    Text(
                        "Includes vehicle profile, codes, readiness and any freeze frame. Sharing is optional."
                    )
                }
            }
        }
        .navigationTitle("Trouble Codes")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static let descriptions = [
        "P0101": "Mass air flow sensor range or performance",
        "P0171": "Fuel mixture too lean on bank 1",
        "P0174": "Fuel mixture too lean on bank 2",
        "P0300": "Misfire detected on random or multiple cylinders",
        "P0420": "Catalyst efficiency below threshold on bank 1",
        "P0430": "Catalyst efficiency below threshold on bank 2",
        "P0442": "Small leak detected in the evaporative emissions system",
        "P0455": "Large leak detected in the evaporative emissions system",
        "P0456": "Very small leak detected in the evaporative emissions system",
    ]
}

struct ReadinessView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        List {
            Section {
                if let result = session.diagnostics.readiness {
                    LabeledContent("Check engine light", value: result.checkEngine ? "On" : "Off")
                    LabeledContent("Stored code count") {
                        AnimatedValue(
                            result.storedCount.formatted(), value: Double(result.storedCount))
                    }
                    ForEach(result.monitors.keys.sorted(), id: \.self) { name in
                        let complete = result.monitors[name] == true
                        LabeledContent(name) {
                            HStack(spacing: 6) {
                                Image(
                                    systemName: complete ? "checkmark.circle.fill" : "circle.dashed"
                                )
                                .accessibilityHidden(true)
                                Text(complete ? "Ready" : "Incomplete")
                            }
                            .foregroundStyle(complete ? Color.green : .secondary)
                        }
                        .accessibilityIdentifier("monitor.\(name)")
                    }
                } else {
                    Text("Readiness unavailable").foregroundStyle(.secondary)
                }
            } header: {
                SourceLabel().textCase(nil)
            } footer: {
                Text(
                    "Readiness shows which supported self-tests have completed since codes were last cleared."
                )
            }
        }
        .navigationTitle("Emissions Readiness")
        .navigationBarTitleDisplayMode(.inline)
    }
}
