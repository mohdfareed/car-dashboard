import SwiftUI

struct DeveloperView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        let recorder = session.recorder
        List {
            Section {
                if !session.isSimulation {
                    if recorder.active != nil {
                        Button("Finish & Save", systemImage: "stop.circle.fill") { recorder.stop() }
                    } else {
                        Button("Run Check", systemImage: "play.circle") {
                            session.startVehicleCheck()
                        }
                        .disabled(!session.canStartVehicleCheck)
                    }
                    if let problem = recorder.problem {
                        Label(problem, systemImage: "exclamationmark.triangle")
                    }
                }
                if !recorder.files.isEmpty {
                    NavigationLink("Saved Checks") { SavedChecks() }
                }
            } header: {
                SourceLabel().textCase(nil)
            } footer: {
                if session.isSimulation {
                    Text("These results use sample data.")
                } else if recorder.active != nil {
                    Text(
                        "Checking the connection and readings. Stay parked. Results save automatically after one minute."
                    )
                } else if session.state == .live && !session.canStartVehicleCheck {
                    Text("Park to run the check.")
                } else {
                    Text(
                        "Run a one-minute check while parked. A report is saved on this phone. Checkmarks indicate available signals and configured alarms."
                    )
                }
            }
            if recorder.active != nil {
                CoverageSection(report: recorder.report)
            }
            FeatureChecklist(sections: session.featureSections)
        }
        .navigationTitle("Vehicle Check")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            recorder.refresh()
            session.showingDiagnostics = true
        }
        .onDisappear { session.showingDiagnostics = false }
    }
}

private struct SavedChecks: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        let recorder = session.recorder
        List {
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
                } footer: {
                    Text(
                        "The five most recent checks stay on this iPhone. Swipe to delete. Share only with someone you trust."
                    )
                }
            }
        }
        .navigationTitle("Saved Checks")
    }
}

struct RecordingDetail: View {
    @Environment(VehicleSession.self) private var session
    @Environment(\.dismiss) private var dismiss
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
                        Button("Run Follow-Up") {
                            session.startVehicleCheck(after: visit)
                            dismiss()
                        }
                        .disabled(session.recorder.active != nil || !session.canStartVehicleCheck)
                    }
                }
                CoverageSection(report: report)
                if let features = report.features {
                    FeatureChecklist(sections: features)
                }
            } else if failed {
                Text("Couldn’t read the report. The file may still contain useful events.")
            } else {
                ProgressView()
            }
            ShareLink(item: url) { Label("Share Recording", systemImage: "square.and.arrow.up") }
        }
        .navigationTitle("Vehicle Check")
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
        let checks: [IntegrationReport.Check] =
            report.end == nil || report.features != nil
            ? [.bluetooth, .setup, .background] : IntegrationReport.Check.allCases
        Section {
            ForEach(checks, id: \.self) { check in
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
            Text("Connection")
        }
        if let failure = report.lastFailure {
            Section("Last connection issue") { Text(failure) }
        }
    }
}
