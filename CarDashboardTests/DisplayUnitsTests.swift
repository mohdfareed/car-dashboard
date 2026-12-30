import Foundation
import Testing

@testable import CarDashboard

@MainActor
struct DisplayUnitsTests {
    private let storage = TestStorage()

    @Test func tachometerUsesThousandsWithoutRoundingDiagnosticReadings() {
        let rpm = Metric.rpm
        #expect(rpm.dashboardValue(nil, .us) == "—")
        #expect(rpm.dashboardValue(800, .us) == 0.8.formatted() + "k")
        #expect(rpm.dashboardValue(725, .metric) == 0.7.formatted() + "k")
        #expect(rpm.format(800, .us, includingUnit: true) == "800 rpm")
        #expect(
            rpm.dashboardValue(1_000, .us) == 1.0.formatted(.number.precision(.fractionLength(1)))
                + "k")
        #expect(rpm.dashboardValue(2_423, .metric) == 2.4.formatted() + "k")
        #expect(rpm.format(2_423, .metric, includingUnit: true) == "2423 rpm")
    }

    @Test func systemRespectsPhonePreferencesIndependentlyOfRegion() {
        let preferences = Preferences()
        #expect(preferences.units == .system)
        #expect(preferences.displayUnits(for: Locale(identifier: "en-US")) == .us)
        #expect(preferences.displayUnits(for: Locale(identifier: "en-CA")) == .metric)
        let uk = preferences.displayUnits(for: Locale(identifier: "en-GB"))
        #expect(uk.distance == .miles)
        #expect(uk.temperature == .celsius)
        let mixed = preferences.displayUnits(
            for: Locale(identifier: "en-US-u-ms-metric-mu-fahrenhe"))
        #expect(mixed.system == .metric)
        #expect(mixed.distance == .kilometers)
        #expect(mixed.temperature == .fahrenheit)
    }

    @Test func overridesChangeReadingsAndGaugesIndependently() {
        var preferences = Preferences()
        preferences.units = .metric
        preferences.fuelPrice = 1.25
        preferences.distanceOverride = .miles
        let miles = preferences.displayUnits()
        #expect(Metric.coolant.unit(miles) == "°C")
        #expect(Metric.speed.unit(miles) == "mph")
        #expect(Metric.speed.scale(miles) == 0...160)
        for metric in [Metric.tripDistance, .estimatedRange, .sinceClear, .milDistance] {
            #expect(metric.unit(miles) == "mi")
            #expect(abs(metric.convert(16.09344, miles) - 10) < 0.001)
        }
        preferences.temperatureOverride = .fahrenheit
        let mixed = preferences.displayUnits()
        for metric in Metric.allCases where metric.definition.unit == "°C" {
            #expect(metric.unit(mixed) == "°F")
            #expect(metric.convert(100, mixed) == 212)
        }
        #expect(Metric.coolant.scale(mixed) == 32...284)
        #expect(Metric.tirePressure.unit(mixed) == "kPa")
        #expect(Metric.tripFuel.unit(mixed) == "L")
        #expect(Metric.economy.unit(mixed) == "L/100 km")
        #expect(preferences.fuelPrice == 1.25)

        preferences.distanceOverride = nil
        #expect(Metric.speed.scale(preferences.displayUnits()) == 0...240)
        #expect(preferences.displayUnits().temperature == .fahrenheit)
        preferences.temperatureOverride = nil
        #expect(preferences.displayUnits() == .metric)
    }

    @Test func pressureOverrideUsesTheSensorUnitsAndKeepsSmallChangesVisible() {
        var units = DisplayUnits.us
        #expect(Metric.vaporPressure.unit(units) == "Pa")
        units.pressureOverride = .bar
        for metric in [Metric.manifold, .fuelPressure, .barometric, .tirePressure] {
            #expect(metric.unit(units) == "bar")
            #expect(metric.convert(235, units) == 2.35)
        }
        #expect(Metric.vaporPressure.format(-230, units) != Metric.vaporPressure.format(0, units))
        units.pressureOverride = .kPa
        #expect(Metric.vaporPressure.convert(-230, units) == -0.23)
        units.pressureOverride = .psi
        #expect(abs(Metric.tirePressure.convert(220, units) - 31.91) < 0.01)
        #expect(Metric.speed.unit(units) == "mph")
    }

    @Test func reportAndTireTemperaturesFollowOverrides() throws {
        var preferences = Preferences()
        preferences.units = .us
        preferences.temperatureOverride = .celsius
        preferences.distanceOverride = .kilometers
        let units = preferences.displayUnits()
        let sensor = try #require(Drive.tires(at: .now).sensors.first)
        #expect(sensor.temperature(units.temperature) == "31°C")
        #expect(sensor.pressure(units.pressure) == "33")
        let report = Drive.diagnostics(fault: true).summary(
            vehicle: .camry, source: .simulation, units: units)
        #expect(report.contains("44 km/h"))
        #expect(report.contains("88 °C"))
        #expect(Metric.economy.unit(units) == "mpg")
    }

    @Test func cachedReadingsChangeUnitsWithoutChangingAgeOrPrecision() throws {
        let url = storage.snapshotURL
        let session = VehicleSession(defaults: storage.defaults, snapshotURL: url)
        session.preferences.units = .metric
        let date = Date.now.addingTimeInterval(-600)
        let snapshot = VehicleSnapshot(
            date: date, name: "Sample", fuelPercent: 50, range: "101", distance: "16.1",
            distanceUnit: "km",
            units: .metric,
            trip: .init(
                rangeKilometers: 100.6, distanceKilometers: 16.09344,
                litersToFill: 35, litersUsed: 2))
        try snapshot.save(to: url)
        session.preferences.pricePerLiter = 1.25
        let priced = try #require(VehicleSnapshot.forWidget(from: url))
        #expect(priced.fillCost == Metric.fillCost.format(43.75, .metric))
        #expect(priced.tripCost == Metric.tripCost.format(2.5, .metric))
        #expect(priced.date == date)
        session.preferences.pricePerLiter = nil
        session.preferences.distanceOverride = .miles
        let miles = try #require(VehicleSnapshot.forWidget(from: url))
        #expect(miles.fillCost == nil && miles.tripCost == nil)
        #expect(miles.range == Metric.estimatedRange.format(100.6, .us))
        #expect(miles.distance == Metric.tripDistance.format(16.09344, .us))
        #expect(miles.distanceUnit == "mi")
        #expect(miles.displayUnits.pressure == .kPa)
        #expect(miles.displayUnits.temperature == .celsius)
        session.preferences.temperatureOverride = .fahrenheit
        let warmer = try #require(VehicleSnapshot.forWidget(from: url))
        #expect(warmer.displayUnits.temperature == .fahrenheit)
        #expect(warmer.date == snapshot.date)
        session.preferences.distanceOverride = nil
        let reset = try #require(VehicleSnapshot.forWidget(from: url))
        #expect(reset.range == snapshot.range)
        #expect(reset.distanceUnit == "km")
        #expect(reset.displayUnits.temperature == .fahrenheit)
    }
}
