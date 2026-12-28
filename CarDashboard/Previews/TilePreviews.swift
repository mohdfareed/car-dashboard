#if DEBUG
    import SwiftUI

    private struct TilePair: View {
        let metric: Metric

        var body: some View {
            PreviewDrive {
                VStack(spacing: 12) {
                    DashboardTile(widget: DashboardWidget(metric), large: true) {}
                        .frame(width: 290, height: 290 * DashboardTile.largeHeightRatio)
                    DashboardTile(widget: DashboardWidget(metric), large: false) {}
                        .frame(width: 153, height: 110)
                }
                .padding()
                .background(Color(uiColor: .systemGroupedBackground))
            }
        }
    }

    #Preview("Gauge", traits: .sizeThatFitsLayout) {
        TilePair(metric: .speed)
    }

    #Preview("Engine speed at idle", traits: .sizeThatFitsLayout) {
        Instrument(metric: .rpm, value: 800, units: .us, color: .blue)
            .frame(width: 290, height: 290 * Instrument.heightRatio)
    }

    #Preview("Estimated range", traits: .sizeThatFitsLayout) {
        TilePair(metric: .estimatedRange).preferredColorScheme(.dark)
    }

    #Preview("Cost to fill", traits: .sizeThatFitsLayout) {
        TilePair(metric: .fillCost)
    }

    #Preview("Compact tiles", traits: .sizeThatFitsLayout) {
        PreviewDrive {
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    DashboardTile(widget: .gauge(.speed), large: false) {}
                    DashboardTile(widget: .calculation(.fillCost), large: false) {}
                }
                GridRow {
                    DashboardTile(widget: .gear, large: false) {}
                    DashboardTile(widget: .tires, large: false) {}
                }
            }
            .frame(width: 318, height: 232)
            .padding()
            .background(Color(uiColor: .systemGroupedBackground))
        }
    }

    #Preview("Gear", traits: .sizeThatFitsLayout) {
        TilePair(metric: .gear)
    }

    #Preview("Tires", traits: .sizeThatFitsLayout) {
        TilePair(metric: .tirePressure)
    }

    #Preview("Gauge · no reading", traits: .sizeThatFitsLayout) {
        Instrument(metric: .rpm, value: nil, units: .us, color: .blue)
            .frame(width: 290, height: 256)
    }
#endif
