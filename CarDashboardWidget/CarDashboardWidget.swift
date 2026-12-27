import SwiftUI
import WidgetKit

private struct Entry: TimelineEntry {
    var date = Date.now
    let snapshot: VehicleSnapshot?
    var appearance = DashboardAppearance()

    static var example: Self {
        Entry(
            snapshot: .init(
                date: .now.addingTimeInterval(-720), name: "Toyota Camry", fuelPercent: 73,
                range: "328", distance: "12.4", distanceUnit: "mi", economy: "24.3 mpg",
                voltage: "13.9 V", checkEngine: false))
    }
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { .example }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? .example : Entry(snapshot: .forWidget(), appearance: .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let appearance = DashboardAppearance.load()
        let entries = VehicleSnapshot.widgetTimeline().map {
            Entry(date: $0.date, snapshot: $0.snapshot, appearance: appearance)
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

@main
struct CarDashboardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: VehicleSnapshot.kind, provider: Provider()) { entry in
            OverviewView(entry: entry)
        }
        .configurationDisplayName("Vehicle Overview")
        .description("See the last readings from your car.")
        .supportedFamilies([.systemLarge])
    }
}

private struct OverviewView: View {
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var systemScheme
    let entry: Entry

    var body: some View {
        let scheme = mode == .fullColor ? entry.appearance.theme.scheme : nil
        VehicleOverview(snapshot: entry.snapshot)
            .tint(entry.appearance.color.tint)
            .containerBackground(.background, for: .widget)
            .environment(\.colorScheme, scheme ?? systemScheme)
    }
}

#Preview(as: .systemLarge) {
    CarDashboardWidget()
} timeline: {
    Entry.example
    Entry(snapshot: nil)
}
