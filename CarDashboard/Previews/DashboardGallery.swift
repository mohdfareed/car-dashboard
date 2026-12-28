#if DEBUG
    import SwiftUI

    /// A fixed drive lets the same numbers sit side by side at both dashboard sizes.
    struct DashboardGallery: View {
        private let normal = sample()
        private let caution = sample(caution: true)
        private let warning = sample(warning: true)
        private let unassigned = sample(unassigned: true)
        private let empty = VehicleSession(
            defaults: UserDefaults(suiteName: "Gallery.Empty")!, source: .simulation)

        private let driving: [Metric] = [
            .speed, .rpm, .gear, .tirePressure, .tripDistance, .tripFuel, .estimatedRange,
            .fillCost,
            .fuel, .fuelRemaining, .coolant, .voltage,
        ]

        var body: some View {
            VStack(alignment: .leading, spacing: 32) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Car Dashboard").font(.largeTitle.bold())
                    Spacer()
                    Text(
                        "\(DashboardWidget.catalog.count) tiles · Large and compact · Vehicle Overview"
                    )
                    .font(.title3).foregroundStyle(.secondary)
                }
                section("Driving", items: driving.map { ($0, normal) })
                section(
                    "Attention",
                    items: [
                        (.rpm, caution), (.estimatedRange, caution), (.coolant, caution),
                        (.fuel, caution),
                        (.rpm, warning), (.estimatedRange, warning), (.coolant, warning),
                        (.tirePressure, warning),
                    ])
                homeScreen
                let others = DashboardWidget.catalog.map(\.metric).filter { !driving.contains($0) }
                section(
                    "Vehicle readings",
                    items: others.map { ($0, normal) } + [(.tirePressure, unassigned)])
                section(
                    "Waiting for data",
                    items: [
                        (.rpm, empty), (.gear, empty), (.tirePressure, empty),
                        (.tripDistance, empty),
                    ])
            }
            .padding(32)
            .frame(width: 1788)
            .background(Color(uiColor: .systemGroupedBackground))
            .environment(\.locale, Locale(identifier: "en_US"))
        }

        private func section(_ name: String, items: [(Metric, VehicleSession)]) -> some View {
            VStack(alignment: .leading, spacing: 16) {
                Text(name).font(.title2.bold())
                ForEach(0..<((items.count + 3) / 4), id: \.self) { row in
                    HStack(spacing: 24) {
                        ForEach((row * 4)..<min(row * 4 + 4, items.count), id: \.self) { i in
                            let (metric, session) = items[i]
                            let widget = DashboardWidget(metric)
                            HStack(spacing: 12) {
                                DashboardTile(widget: widget, large: true) {}
                                    .frame(width: 248, height: 248 * DashboardTile.largeHeightRatio)
                                DashboardTile(widget: widget, large: false) {}
                                    .frame(width: 153, height: 110)
                            }
                            .environment(session)
                        }
                    }
                }
            }
        }

        private var homeScreen: some View {
            let date = Date.now.addingTimeInterval(-720)
            let name = "Toyota Camry"
            var lowFuel = warning.makeSnapshot(name: name, at: date)
            lowFuel?.warnings = [.fuel]
            var simulated = normal.makeSnapshot(name: "Simulation", at: date)
            simulated?.warnings = [
                .engine, .abs, .airbag, .slip, VehicleAlert.pressure.sign, .serviceSoon,
            ]
            let examples: [VehicleSnapshot?] = [
                normal.makeSnapshot(name: name, at: date),
                caution.makeSnapshot(name: name, at: date),
                lowFuel, simulated,
                .init(
                    date: date, name: name, fuelPercent: 100, range: "1024", distance: "208.6",
                    distanceUnit: "km", warnings: [.serviceSoon]),
                .init(
                    date: date, name: name, fuelPercent: 73, distance: "14.2", distanceUnit: "mi"),
                .init(
                    date: date, name: name, fuelPercent: nil, distance: "14.2", distanceUnit: "mi",
                    tripCost: "$2.10"),
                .init(
                    date: date, name: name, fuelPercent: nil, distanceUnit: "mi",
                    warnings: [.engine]),
                .init(date: date, name: name, fuelPercent: nil, distanceUnit: "mi"),
                nil,
            ]
            return VStack(alignment: .leading, spacing: 16) {
                Text("Home Screen").font(.title2.bold())
                ForEach(0..<2) { row in
                    HStack(spacing: 18) {
                        ForEach((row * 5)..<(row * 5 + 5), id: \.self) { i in
                            VehicleOverview(snapshot: examples[i])
                                .tint(.blue).padding(16)
                                .frame(width: 330, height: 345)
                                .background(
                                    Color(uiColor: .secondarySystemGroupedBackground),
                                    in: .rect(cornerRadius: 32))
                        }
                    }
                }
            }
        }

        private static func sample(
            caution: Bool = false, warning: Bool = false, unassigned: Bool = false
        ) -> VehicleSession {
            let suite = "Gallery.\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let session = VehicleSession(defaults: defaults, source: .simulation)
            session.preferences.units = .us
            session.prepareSimulation()
            session.sampleSimulation(seconds: 12, at: .now)
            if warning { session.simulateGeneratedAlarms(true) }
            if unassigned { session.setTireOrder(nil) }
            let fuel = warning ? 8.0 : caution ? 18.0 : 73.0
            let tank = Drive.vehicle.tankLiters ?? 0
            let values: [Metric: Double] = [
                .speed: 104.6, .rpm: warning ? 6500 : caution ? 6100 : 1800,
                .coolant: warning ? 112 : caution ? 102 : 90,
                .fuel: fuel, .fuelRemaining: tank * fuel / 100, .estimatedRange: fuel * 6.46,
                .tripDistance: 22.85, .tripFuel: 2.27, .economy: 9.93,
            ]
            for (metric, value) in values { session.readings[metric]?.record(value) }
            session.preferences.fuelPrice = 3.50
            return session
        }
    }

    #Preview("All tiles and widgets", traits: .sizeThatFitsLayout) {
        DashboardGallery()
    }
#endif
