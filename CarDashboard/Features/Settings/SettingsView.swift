import SwiftUI

struct SettingsView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        @Bindable var session = session
        NavigationStack {
            Form {
                Section("Vehicle") {
                    NavigationLink {
                        ConnectionView()
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "car.fill")
                                .font(.title)
                                .foregroundStyle(.white)
                                .frame(width: 54, height: 54)
                                .background(.blue.gradient, in: .rect(cornerRadius: 14))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(session.vehicle.name).font(.headline)
                                Text(
                                    session.isSimulation
                                        ? session.preferences.drive.rawValue
                                        : session.vehicle.details
                                )
                                .font(.subheadline).foregroundStyle(.secondary)
                                SourceLabel()
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .accessibilityIdentifier("vehicle")
                    NavigationLink {
                        AlertsView()
                    } label: {
                        Label("Alarms", systemImage: "bell.badge")
                    }
                }
                Section("Dashboard") {
                    NavigationLink {
                        FuelPriceView()
                    } label: {
                        LabeledContent {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                if let status = session.fuelPriceStatus {
                                    Text(status).font(.caption).foregroundStyle(.secondary)
                                }
                                Text(session.fuelPriceLabel).layoutPriority(1)
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        } label: {
                            Label("Fuel Price", systemImage: "fuelpump")
                        }
                    }
                    .accessibilityIdentifier("fuelPrice")
                    Toggle(isOn: $session.preferences.keepAwake) {
                        Label("Keep Screen On", systemImage: "sun.max")
                    }
                }
                Section {
                    Picker(selection: $session.preferences.units) {
                        ForEach(UnitSystem.allCases, id: \.self) { Text($0.rawValue) }
                    } label: {
                        Label("General", systemImage: "ruler")
                    }
                    Picker(selection: $session.preferences.temperatureOverride) {
                        Text("Off").tag(nil as TemperatureUnit?)
                        ForEach(TemperatureUnit.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    } label: {
                        Label("Temperature", systemImage: "thermometer.medium")
                    }
                    Picker(selection: $session.preferences.distanceOverride) {
                        Text("Off").tag(nil as DistanceUnit?)
                        ForEach(DistanceUnit.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    } label: {
                        Label("Distance", systemImage: "road.lanes")
                    }
                    Picker(selection: $session.preferences.pressureOverride) {
                        Text("Off").tag(nil as PressureUnit?)
                        ForEach(PressureUnit.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    } label: {
                        Label("Pressure", systemImage: "barometer")
                    }
                } header: {
                    Text("Units")
                } footer: {
                    Text("Off follows General. Distance also controls speed and range.")
                }
                Section("Appearance") {
                    Picker(selection: $session.preferences.appearance) {
                        ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue) }
                    } label: {
                        Label("Theme", systemImage: "circle.lefthalf.filled")
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        LabeledContent("Gauge Color", value: session.preferences.color.rawValue)
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 44), spacing: 0)], spacing: 4
                        ) {
                            ForEach(DialColor.allCases, id: \.self) { color in
                                Button {
                                    session.preferences.color = color
                                } label: {
                                    Circle()
                                        .fill(color.tint.gradient)
                                        .frame(width: 28, height: 28)
                                        .overlay {
                                            if session.preferences.color == color {
                                                Circle().strokeBorder(.primary, lineWidth: 2)
                                                    .padding(-5)
                                            }
                                        }
                                        .frame(width: 44, height: 44)
                                        .contentShape(.circle)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(color.rawValue)
                                .accessibilityAddTraits(
                                    session.preferences.color == color ? .isSelected : [])
                            }
                        }
                    }
                }
                Section {
                    NavigationLink {
                        DeveloperView()
                    } label: {
                        Label("Vehicle Check", systemImage: "stethoscope")
                    }
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("About", systemImage: "info.circle")
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("Settings")
        }
    }
}

private struct AboutView: View {
    private var info: [String: Any] { Bundle.main.infoDictionary ?? [:] }

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    AppIcon(size: 92).accessibilityHidden(true)
                    Text(info["CFBundleDisplayName"] as? String ?? "Car Dashboard").font(
                        .title2.bold())
                    let version = info["CFBundleShortVersionString"] as? String ?? "—"
                    let build = info["CFBundleVersion"] as? String ?? "—"
                    Text("Version \(version) (\(build))").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                NavigationLink("Privacy Policy") {
                    ScrollView {
                        if let url = Bundle.main.url(forResource: "Privacy", withExtension: "md"),
                            let policy = try? String(contentsOf: url, encoding: .utf8)
                        {
                            Text(policy).padding()
                        } else {
                            Text("Privacy policy unavailable.")
                        }
                    }
                    .navigationTitle("Privacy Policy")
                    .navigationBarTitleDisplayMode(.inline)
                }
                NavigationLink("Licenses & Notices") {
                    List {
                        Section("Software") {
                            Text(
                                "Car Dashboard uses Apple system frameworks, including SwiftUI, Charts and Core Bluetooth. No third-party libraries are bundled."
                            )
                        }
                        Section("Vehicle data") {
                            Text(
                                "Toyota signal definitions adapted from the [OBDb](https://github.com/OBDb) by OBDb contributors. The selected definitions and their Swift adaptations are licensed under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)."
                            )
                            Link(
                                "Camry signal definitions",
                                destination: URL(
                                    string:
                                        "https://github.com/OBDb/Toyota-Camry/blob/ec3122d30aaaf34ec173dda20a03ff37bdb50b76/signalsets/v3/default.json"
                                )!)
                            Link(
                                "Experimental oil counter",
                                destination: URL(
                                    string:
                                        "https://github.com/OBDb/Toyota-Camry/blob/51ba9b0e9e649944152f39ed8fc03c000c22598c/signalsets/v3/default.json#L729-L732"
                                )!)
                            Link(
                                "Toyota comparison references",
                                destination: URL(
                                    string:
                                        "https://github.com/commaai/opendbc/blob/master/opendbc/dbc/generator/toyota/_toyota_2017.dbc"
                                )!)
                            Link(
                                "Toyota tire pressure reference",
                                destination: URL(string: "https://www.scangauge.com/toyota-tpms/")!)
                        }
                        Section("Trademarks") {
                            Text(
                                "Toyota and Camry are trademarks of Toyota Motor Corporation. OBDLink is a trademark of OBD Solutions. This independent app is not affiliated with either company."
                            )
                        }
                    }
                    .navigationTitle("Licenses & Notices")
                    .navigationBarTitleDisplayMode(.inline)
                }
            } footer: {
                Text(
                    "Set up while parked. Use the car’s instruments for driving. Readings and estimates may be inaccurate, delayed or unavailable. Never rely on an estimate to decide when to refuel."
                )
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}
