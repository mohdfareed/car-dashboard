#if DEBUG
    import SwiftUI

    private struct TilePair: View {
        let metric: Metric

        var body: some View {
            PreviewDrive {
                VStack(spacing: 12) {
                    WidgetButton(widget: DashboardWidget(metric), large: true) {}
                        .frame(width: 290)
                    WidgetButton(widget: DashboardWidget(metric), large: false) {}
                        .frame(width: 180, height: 112)
                }
                .padding()
                .background(Color(uiColor: .systemGroupedBackground))
            }
        }
    }

    #Preview("Gauge", traits: .sizeThatFitsLayout) {
        TilePair(metric: .speed)
    }

    #Preview("Estimated range", traits: .sizeThatFitsLayout) {
        TilePair(metric: .estimatedRange).preferredColorScheme(.dark)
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
