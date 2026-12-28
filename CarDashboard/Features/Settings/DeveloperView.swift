import SwiftUI

struct DeveloperView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        let recorder = session.recorder
        List {
            if recorder.active == nil || recorder.discovery != nil {
                NavigationLink {
                    DiscoveryView()
                } label: {
                    Label(
                        recorder.discovery == nil ? "Vehicle Discovery" : "Continue Discovery",
                        systemImage: "checklist")
                }
                .accessibilityIdentifier("vehicleDiscovery")
            }
            Section {
                if recorder.active != nil {
                    Button("Finish Recording", systemImage: "stop.circle.fill") { recorder.stop() }
                    NavigationLink {
                        ConnectionView()
                    } label: {
                        LabeledContent("Vehicle", value: session.connectionTitle)
                    }
                    if session.offers(.tirePressure) && session.state == .live {
                        NavigationLink {
                            ReadingDetail(metric: .tirePressure)
                        } label: {
                            Label("Tire Pressure", systemImage: "tirepressure")
                        }
                    }
                } else {
                    Button("Record Test", systemImage: "record.circle") { session.startRecording() }
                        .disabled(session.source == .simulation)
                }
                if let problem = recorder.problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                }
            } header: {
                Text("Connection test")
            } footer: {
                if session.source == .simulation {
                    Text("End Simulation to record a real adapter test.")
                } else if recorder.discovery != nil {
                    Text("Return to Vehicle Discovery to continue this test.")
                } else if recorder.active != nil && session.state == .live {
                    Text(
                        "Stay parked. Confirm the profile in Vehicle. If needed, retry a tire scan in Tire Pressure. To check background readings, enable Connect in Background in Vehicle, then lock the phone briefly."
                    )
                } else if recorder.active != nil {
                    Text(
                        "Stay parked. Use Vehicle to connect. Keep recording through retries, then finish even if the connection failed."
                    )
                } else {
                    Text(
                        "Start before pairing. Records up to 30 minutes or 6 MB of connection events, diagnostic replies, readings and faults. VINs and Bluetooth IDs are excluded. Nothing is sent automatically."
                    )
                }
            }
            if recorder.discovery == nil { OdometerSection() }
            if recorder.active != nil { CoverageSection(report: recorder.report) }
            if !recorder.files.isEmpty {
                Section {
                    ForEach(recorder.files, id: \.self) { url in
                        HStack {
                            NavigationLink {
                                RecordingDetail(url: url)
                            } label: {
                                let created = try? url.resourceValues(forKeys: [.creationDateKey])
                                    .creationDate
                                VStack(alignment: .leading) {
                                    if let visit = DiscoveryVisit(file: url) {
                                        Text(visit.label).font(.headline)
                                    }
                                    Text(
                                        created?.formatted(date: .abbreviated, time: .standard)
                                            ?? url.lastPathComponent)
                                }
                            }
                            ShareLink(item: url) {
                                Label("Share Recording", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.borderless)
                            .labelStyle(.iconOnly)
                        }
                    }
                    .onDelete { offsets in
                        let files = recorder.files
                        for index in offsets { recorder.delete(files[index]) }
                    }
                } header: {
                    Text("Saved tests")
                } footer: {
                    Text(
                        "The five most recent tests stay on this iPhone. Swipe to delete. Share only with someone you trust."
                    )
                }
            }
        }
        .navigationTitle("Developer")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { recorder.refresh() }
    }
}

private struct OdometerSection: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        Section {
            switch session.odometerTest {
            case .requested, .reading:
                HStack {
                    ProgressView()
                    Text("Checking odometer…")
                }
            default:
                Button("Test Odometer", systemImage: "gauge.with.needle") {
                    session.requestOdometerTest()
                }
                .disabled(!session.canTestOdometer)
            }
            if case .finished(let readings) = session.odometerTest {
                OdometerValues(readings: readings)
            }
        } header: {
            Text("Odometer")
        } footer: {
            switch session.odometerTest {
            case .finished:
                Text(
                    "Unverified readings. Compare with the dash now and again after a trip. Mileage is not saved."
                )
            case .parkRequired:
                Text("Couldn’t confirm a stop in Park. Stay parked and retry.")
            default:
                Text(
                    "Connect the CX to the Camry, shift to Park and stay parked. This read-only test briefly pauses other readings."
                )
            }
        }
        .privacySensitive()
    }

}

struct OdometerValues: View {
    @Environment(VehicleSession.self) private var session
    let readings: OdometerReadings

    var body: some View {
        LabeledContent("Standard OBD", value: display(readings.standard))
        LabeledContent("Manufacturer", value: display(readings.manufacturer))
        LabeledContent("Instrument cluster", value: display(readings.broadcast))
    }

    private func display(_ result: OdometerReadings.Result) -> String {
        switch result {
        case .notAdvertised: return "Not advertised"
        case .unavailable: return "No reading"
        case .unrecognized: return "Unrecognized"
        case .unknownUnit(let count): return "\(count.formatted()) · unit unknown"
        case .miles(let miles): return "\(miles.formatted()) mi"
        case .kilometers(let km):
            let distance = session.units.distance == .miles ? km / 1.609344 : km
            let value = distance.formatted(.number.precision(.fractionLength(0...1)))
            return "\(value) \(Metric.tripDistance.unit(session.units))"
        }
    }
}

struct RecordingDetail: View {
    @Environment(VehicleSession.self) private var session
    let url: URL
    @State private var report: IntegrationReport?
    @State private var failed = false

    var body: some View {
        List {
            if let report {
                Section {
                    Text(report.device)
                    Text(report.end ?? "Interrupted · partial recording").foregroundStyle(
                        .secondary)
                }
                if let visit = report.visit {
                    Section(visit.label) {
                        ForEach(DiscoveryStep.allCases) { step in
                            if let result = report.steps[step.rawValue] {
                                Label {
                                    VStack(alignment: .leading) {
                                        Text(step.title)
                                        Text(result.detail).font(.subheadline).foregroundStyle(
                                            .secondary)
                                    }
                                } icon: {
                                    Image(
                                        systemName: result.passed
                                            ? "checkmark.circle.fill" : "arrow.clockwise.circle"
                                    )
                                    .foregroundStyle(result.passed ? Color.green : .orange)
                                }
                            }
                        }
                        if let pending = report.unfinished.flatMap(DiscoveryStep.init(rawValue:)) {
                            LabeledContent("Unfinished", value: pending.title)
                        }
                        NavigationLink("Start Follow-Up") { DiscoveryView(previous: report) }
                            .disabled(session.recorder.active != nil)
                    }
                }
                CoverageSection(report: report)
            } else if failed {
                Text("Couldn’t read the report. The file may still contain useful events.")
            } else {
                ProgressView()
            }
            ShareLink(item: url) { Label("Share Recording", systemImage: "square.and.arrow.up") }
        }
        .navigationTitle(report?.visit == nil ? "Connection Test" : "Vehicle Discovery")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                report = try await Task.detached(priority: .userInitiated) { [url] in
                    try IntegrationReport.load(url)
                }.value
            } catch { failed = true }
        }
    }
}

private struct CoverageSection: View {
    let report: IntegrationReport

    var body: some View {
        Section {
            ForEach(IntegrationReport.Check.allCases, id: \.self) { check in
                let result = report.checks[check]
                LabeledContent {
                    Text(result?.detail ?? "Not tested")
                } label: {
                    Label {
                        Text(check.rawValue)
                    } icon: {
                        if let result {
                            Image(
                                systemName: result.passed
                                    ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                            )
                            .foregroundStyle(result.passed ? Color.green : .orange)
                        } else {
                            Image(systemName: "minus.circle").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } header: {
            Text("Integration report")
        } footer: {
            Text(
                "Shows what the app could read during this test. A checkmark does not indicate vehicle health."
            )
        }
        if let failure = report.lastFailure {
            Section("Last connection issue") { Text(failure) }
        }
    }
}
