#if DEBUG
    import SwiftUI

    private struct WidgetSample: View {
        var warnings: [VehicleWarning] = []

        var body: some View {
            VehicleOverview(
                snapshot: VehicleSnapshot(
                    date: .now.addingTimeInterval(-1080), name: "Toyota Camry", fuelPercent: 73,
                    range: "293", distance: "14.2", distanceUnit: "mi",
                    fillCost: "$17.48", tripCost: "$2.10", warnings: warnings)
            )
            .padding()
            .frame(width: 330, height: 345)
            .background(.background, in: .rect(cornerRadius: 32))
        }
    }

    #Preview("Vehicle Overview", traits: .sizeThatFitsLayout) {
        WidgetSample().tint(.blue)
    }

    #Preview("Multiple signs", traits: .sizeThatFitsLayout) {
        WidgetSample(warnings: [.engine, .abs, VehicleAlert.pressure.sign])
            .tint(.mint)
            .preferredColorScheme(.dark)
    }

    #Preview("Disconnected", traits: .sizeThatFitsLayout) {
        VehicleOverview(snapshot: nil).padding().frame(width: 330, height: 345)
    }
#endif
