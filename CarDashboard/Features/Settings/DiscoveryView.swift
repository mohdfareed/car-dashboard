import SwiftUI

struct DiscoveryView: View {
    @Environment(VehicleSession.self) private var session
    var previous: IntegrationReport?
    @State private var selected: DiscoveryStep?
    @State private var recording: URL?

    var body: some View {
        let recorder = session.recorder
        List {
            if let guide = recorder.discovery {
                DiscoveryGuide(guide: guide)
                if (session.readings[.speed]?.value ?? 0) <= 0 {
                    Section {
                        Button("Finish & Save", systemImage: "stop.circle.fill") {
                            recorder.stop()
                        }.disabled(guide.waiting || guide.phase != .baseline)
                    }
                }
            } else if let recording, recorder.files.contains(recording) {
                Section {
                    Label(recorder.report.end ?? "Saved", systemImage: "checkmark.circle")
                    NavigationLink("Review Test") { RecordingDetail(url: recording) }
                    ShareLink(item: recording) {
                        Label("Share Recording", systemImage: "square.and.arrow.up")
                    }
                } footer: {
                    Text(
                        "Open this saved test later to add a follow-up. Share only with someone you trust."
                    )
                }
            } else {
                introduction
            }
            if let problem = recorder.problem { Text(problem) }
        }
        .navigationTitle("Vehicle Discovery")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if recorder.discovery != nil { recording = recorder.active }
        }
    }

    @ViewBuilder private var introduction: some View {
        Section {
            Label(
                "Park outdoors, select Park and apply the parking brake. Keep the phone put away while moving.",
                systemImage: "parkingsign.circle")
            Label(
                "Start before pairing or with the vehicle already connected. Skip anything unsafe or unavailable.",
                systemImage: "checklist")
            Label(
                "Compare readings without changing vehicle settings. Restore each control before moving on.",
                systemImage: "gauge.with.dots.needle.33percent")
        } footer: {
            Text(
                "Records up to 30 minutes or 6 MB on this iPhone. The export includes diagnostic replies, speed, faults, test steps and changes in selected signals. VINs, odometer values and raw monitored frames are excluded."
            )
        }
        if let previous, let visit = previous.visit {
            Section {
                Picker(
                    "Start with",
                    selection: Binding(get: { selected ?? suggested }, set: { selected = $0 })
                ) {
                    ForEach(DiscoveryStep.allCases) { Text($0.title).tag($0) }
                }
                if let prior = previous.steps[(selected ?? suggested).rawValue] {
                    LabeledContent("Last result", value: prior.detail)
                }
            } header: {
                Text("Follow-up to \(visit.label)")
            } footer: {
                Text(
                    "Use the same car. You can repeat just one check. The new report keeps the test ID and gets a new visit number."
                )
            }
        }
        Section {
            Button(
                previous == nil ? "Start Discovery" : "Start Follow-Up",
                systemImage: "record.circle"
            ) {
                let visit = session.recorder.nextVisit(after: previous?.visit)
                session.startRecording(visit: visit)
                recording = session.recorder.active
                session.recorder.discovery?.select(selected ?? suggested)
                session.recorder.checkpoint(selected ?? suggested, "Started · \(visit.label)")
            }
            .disabled(session.source != .obd || session.recorder.active != nil)
        } footer: {
            if session.source == .simulation { Text("End Simulation before recording.") }
        }
    }

    private var suggested: DiscoveryStep {
        guard let previous else { return .connection }
        return previous.unfinished.flatMap(DiscoveryStep.init(rawValue:))
            ?? DiscoveryStep.allCases.first { previous.steps[$0.rawValue]?.passed == false }
            ?? DiscoveryStep.allCases.first { previous.steps[$0.rawValue] == nil } ?? .connection
    }
}

private struct DiscoveryGuide: View {
    @Environment(VehicleSession.self) private var session
    let guide: VehicleDiscovery
    @State private var lamps = Set<String>()

    private var recorder: SessionRecorder { session.recorder }
    private var step: DiscoveryStep { guide.step }
    private var busy: Bool { guide.waiting }

    private var nextStep: DiscoveryStep? {
        DiscoveryStep.allCases.drop(while: { $0 != step }).dropFirst().first
    }

    var body: some View {
        Section {
            if (session.readings[.speed]?.value ?? 0) > 0 {
                Label("Recording. Continue when parked.", systemImage: "car.fill")
            } else {
                Picker("Check", selection: Binding(get: { step }, set: select)) {
                    ForEach(DiscoveryStep.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .disabled(busy || guide.phase != .baseline)
                NavigationLink {
                    ConnectionView()
                } label: {
                    LabeledContent("Vehicle", value: session.connectionTitle)
                }
            }
        } header: {
            Text(guide.visit.label)
        } footer: {
            Text(
                "\(recorder.report.steps.count) of \(DiscoveryStep.allCases.count) checks reviewed")
        }
        if (session.readings[.speed]?.value ?? 0) <= 0 {
            Section {
                instructions
                if busy { ProgressView("Reading vehicle…") }
                if let message = guide.message {
                    Text(message).foregroundStyle(.secondary)
                }
            } header: {
                Text(step.title)
            }
            if !busy {
                Section {
                    if guide.phase != .baseline {
                        Button("Cancel Comparison") {
                            guide.finish(
                                "Comparison canceled. Restore the original setting.",
                                success: false, recorder: recorder)
                        }
                    } else if recorder.report.steps[step.rawValue] == nil {
                        Button("Skip This Check") {
                            finish("Skipped", success: false)
                            if let nextStep { select(nextStep) }
                        }
                    } else if let nextStep {
                        Button("Next Check", systemImage: "arrow.right") { select(nextStep) }
                    }
                }
            }
        }
    }

    private func select(_ step: DiscoveryStep) {
        guide.select(step)
        lamps.removeAll()
        recorder.checkpoint(step, "Selected")
    }

    private func finish(_ detail: String, success: Bool = true) {
        guide.finish(detail, success: success, recorder: recorder)
    }

    @ViewBuilder private var instructions: some View {
        switch step {
        case .connection:
            Text(
                "Turn the ignition on. Use Vehicle to connect. If pairing fails, keep recording through a retry."
            )
            Button("Record Connection") {
                finish(session.connectionTitle, success: session.state == .live)
            }
        case .engine:
            Text(
                "Outdoors in Park, start the engine if it’s off. Wait for live readings to settle.")
            let rpm = session.readings[.rpm]?.value
            LabeledContent(
                "Engine speed", value: Metric.rpm.format(rpm, session.units, includingUnit: true))
            if recorder.remainingExtras > 0 && recorder.report.steps[step.rawValue] == nil {
                LabeledContent(
                    "Extra readings to check", value: recorder.remainingExtras.formatted())
            }
            Button("Record Engine Running") {
                let pending = recorder.remainingExtras
                finish(
                    "Engine running · \(session.supported.count) readings · \(recorder.decodedExtras) extra · \(pending) unchecked",
                    success: pending == 0)
            }.disabled((rpm ?? 0) <= 500)
        case .indicators:
            Text(
                "After the startup lights settle, select the lights you can see. Skip if uncertain. Don’t try to trigger any fault."
            )
            ForEach(
                [
                    "Check engine", "ABS", "Brake", "Slip", "Airbag", "Tire pressure",
                    "Maintenance", "Battery", "Oil pressure",
                ], id: \.self
            ) { lamp in
                Toggle(
                    lamp,
                    isOn: Binding(
                        get: { lamps.contains(lamp) },
                        set: { on in
                            if on { lamps.insert(lamp) } else { lamps.remove(lamp) }
                        }))
            }
            Button(lamps.isEmpty ? "No Listed Lights Visible" : "Record Visible Lights") {
                let read = session.activeAlarms.filter(\.isSensor).map(\.rawValue).joined(
                    separator: ", ")
                finish(
                    "Observed: \(lamps.isEmpty ? "none" : lamps.sorted().joined(separator: ", ")) · Reported on: \(read.isEmpty ? "none known" : read)"
                )
            }.disabled(session.state != .live || session.readings[.speed]?.value != 0)
        case .odometer, .returnToPark:
            Text(
                "Compare the readings with the dashboard odometer. Only your comparison and available units are saved."
            )
            captureButton("Check Odometer")
            if let readings = guide.comparedOdometer, !guide.waiting {
                if step == .returnToPark, let before = guide.firstOdometer {
                    DisclosureGroup("Before driving") { OdometerValues(readings: before) }
                }
                OdometerValues(readings: readings)
                Menu("Which reading matches?") {
                    let choices =
                        readings.candidates
                        + (readings.candidates.count > 1 ? ["Multiple readings"] : [])
                        + ["None", "Unsure"]
                    ForEach(choices, id: \.self) { result in
                        Button(result) {
                            finish(
                                "\(result) · \(readings.coverage)",
                                success: result != "None" && result != "Unsure")
                        }
                    }
                }
            }
        case .service:
            Text(
                "Check for a distance counter since the last oil reminder reset. This never resets the car."
            )
            captureButton("Read Counter")
            if let miles = session.serviceCounterMiles,
                recorder.report.steps[step.rawValue]?.passed == true, !busy
            {
                LabeledContent("Since reset", value: OilReminder.distance(miles, in: session.units))
                if session.canUseServiceCounter {
                    NavigationLink("Compare in Maintenance") { MaintenanceView() }
                }
            }
        case .tires:
            Text(
                "Stay in Park while the scanner briefly pauses engine readings. The vehicle may not report every tire."
            )
            captureButton("Read Tires")
            NavigationLink("Tire Pressure") { ReadingDetail(metric: .tirePressure) }
        case .drive:
            Text(
                "Optional. Start while parked, put your phone away and take a normal drive. Return here after stopping in Park. No special maneuvers are needed."
            )
            if !guide.driving {
                Button("Begin Drive") {
                    guide.moved = false
                    guide.driving = true
                    recorder.checkpoint(step, "Drive started")
                }.disabled(!session.parkedForDiscovery)
            } else {
                Button("Back in Park") { finish("Movement and return to Park recorded") }
                    .disabled(!guide.moved || !session.parkedForDiscovery)
            }
            if !session.parkedForDiscovery {
                Text("Needs live speed and Park. Skip if unavailable.").foregroundStyle(.secondary)
            }
        case .doors, .headlights, .hazards, .climate, .electrical:
            switch guide.phase {
            case .baseline:
                Text("Stay in Park. Remember the original setting and change only this control.")
                Text(guide.step.startingPosition).foregroundStyle(.secondary)
                captureButton("Capture Baseline")
            case .changed:
                Text(guide.step.action ?? "")
                captureButton("Capture Change")
            case .restored:
                Text("Restore the original setting, then capture once more.")
                captureButton("Capture Restored State")
            }
        }
    }

    @ViewBuilder private func captureButton(_ title: String) -> some View {
        Button(title) { session.queueCapture(guide) }
            .disabled(busy || !session.parkedForDiscovery || !session.supportsCapture(step))
        if session.state == .live && !session.supportsCapture(step) {
            Text("Unavailable for this vehicle or adapter. You can skip this check.")
                .font(.footnote).foregroundStyle(.secondary)
        } else if !session.parkedForDiscovery {
            Text(
                "Needs a live connection, zero speed and Park. Skip this check if the car can’t report them."
            )
            .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
