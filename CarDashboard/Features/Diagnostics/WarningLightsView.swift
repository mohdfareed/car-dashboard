import SwiftUI

struct WarningLightsView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        let lights = session.warningLights
        List {
            Section {
                lamp(.abs, lights?.abs)
                lamp(.brake, lights?.brake)
                lamp(.slip, lights?.slip)
                lamp(.airbag, lights?.airbag)
            } header: {
                SourceLabel().textCase(nil)
            } footer: {
                Text(
                    "These readings reflect indicator lights only. Use the vehicle’s instrument panel for warnings. Some lights, including the airbag light, are only available in Simulation."
                )
            }
        }
        .navigationTitle("Warning Lights")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func lamp(_ sign: VehicleWarning, _ on: Bool?) -> some View {
        LabeledContent {
            Text(on.map { $0 ? "On" : "Off" } ?? "Unavailable")
                .foregroundStyle(on == true ? Color.orange : .secondary)
        } label: {
            Label {
                Text(sign.name)
            } icon: {
                Image(systemName: sign.symbol)
                    .foregroundStyle(on == true ? Color.orange : .accentColor)
            }
        }
    }
}
