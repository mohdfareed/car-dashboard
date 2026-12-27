import SwiftUI

struct WarningLightsView: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        let lights = session.warningLights
        List {
            Section {
                lamp("ABS", "abs.brakesignal", lights?.abs)
                lamp("Brake", "exclamationmark.brakesignal", lights?.brake)
                lamp("Slip indicator", "car.rear.and.tire.marks", lights?.slip)
                lamp("Airbag", "figure.seated.side.left.airbag.on", lights?.airbag)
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

    private func lamp(_ name: String, _ symbol: String, _ on: Bool?) -> some View {
        LabeledContent {
            Text(on.map { $0 ? "On" : "Off" } ?? "Unavailable")
                .foregroundStyle(on == true ? Color.orange : .secondary)
        } label: {
            Label {
                Text(name)
            } icon: {
                Image(systemName: symbol)
                    .foregroundStyle(on == true ? Color.orange : .accentColor)
            }
        }
    }
}
