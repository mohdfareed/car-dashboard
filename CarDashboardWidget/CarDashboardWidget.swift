import SwiftUI
import WidgetKit

private struct Entry: TimelineEntry {
    let date = Date.now
    let snapshot: VehicleSnapshot?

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
        completion(context.isPreview ? .example : Entry(snapshot: .forWidget()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // The app requests a reload when it saves or clears the summary.
        completion(Timeline(entries: [Entry(snapshot: .forWidget())], policy: .never))
    }
}

@main
struct CarDashboardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: VehicleSnapshot.kind, provider: Provider()) { entry in
            VehicleOverview(snapshot: entry.snapshot)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Vehicle Overview")
        .description("See the last readings from your car.")
        .supportedFamilies([.systemLarge])
    }
}

#Preview(as: .systemLarge) {
    CarDashboardWidget()
} timeline: {
    Entry.example
    Entry(snapshot: nil)
}
