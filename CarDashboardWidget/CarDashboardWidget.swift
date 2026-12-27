import SwiftUI
import WidgetKit

private struct Entry: TimelineEntry {
    var date = Date.now
    let snapshot: VehicleSnapshot?

    static var example: Self {
        Entry(
            snapshot: .init(
                date: .now.addingTimeInterval(-720), name: "Toyota Camry", fuelPercent: 73,
                range: "328", distance: "12.4", distanceUnit: "mi", economy: "24.3 mpg",
                voltage: "13.9 V", checkEngine: false,
                tires: TireSample(
                    date: .now.addingTimeInterval(-720),
                    sensors: [228.0, 234, 221, 227].enumerated().map {
                        .init(id: $0.offset + 1, kPa: $0.element, celsius: 31 - Double($0.offset))
                    }, order: [1, 2, 3, 4])))
    }
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { .example }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? .example : Entry(snapshot: .forWidget()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entries = VehicleSnapshot.widgetTimeline().map {
            Entry(date: $0.date, snapshot: $0.snapshot)
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

@main
struct CarDashboardWidgets: WidgetBundle {
    var body: some Widget {
        CarDashboardWidget()
        TirePressureWidget()
    }
}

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

struct TirePressureWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: VehicleSnapshot.tireKind, provider: Provider()) { entry in
            TireOverview(snapshot: entry.snapshot)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Tire Pressure")
        .description("See the last recorded pressure and temperature for each tire.")
        .supportedFamilies([.systemLarge])
    }
}

#Preview(as: .systemLarge) {
    TirePressureWidget()
} timeline: {
    Entry.example
    Entry(snapshot: nil)
}

#Preview(as: .systemLarge) {
    CarDashboardWidget()
} timeline: {
    Entry.example
    Entry(snapshot: nil)
}
