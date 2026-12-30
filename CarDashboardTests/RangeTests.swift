import Foundation
import Testing

@testable import CarDashboard

@MainActor
struct RangeTests {
    private let storage = TestStorage()

    @Test func firstEstimateUsesTheRatedEconomyAndNeedsATank() throws {
        let estimate = RangeEstimate()
        let initial = try #require(estimate.kilometers(remaining: 3.785411784, vehicle: .camry))
        #expect(abs(Metric.estimatedRange.convert(initial, .us) - 23) < 0.0001)
        #expect(estimate.kilometers(remaining: nil, vehicle: .camry) == nil)
        #expect(estimate.kilometers(remaining: 0, vehicle: .camry) == 0)
        #expect(estimate.kilometers(remaining: 35, vehicle: .generic) == nil)
        #expect(Trip.remaining(level: 101, capacity: 70) == nil)
    }

    @Test func longerDrivesConvergeAndStopsAndGapsDoNotEraseHistory() throws {
        var trip = Trip()
        var estimate = RangeEstimate()
        let start = Date.now
        func sample(_ second: Int, speed: Double? = 90, rate: Double? = 6) {
            estimate.learn(
                trip.sample(speed: speed, rate: rate, at: start.addingTimeInterval(Double(second))))
        }
        func range() throws -> Double {
            try #require(estimate.kilometers(remaining: 35, vehicle: .camry))
        }
        let initial = try range()
        for t in 0...600 { sample(t) }
        let firstLiter = try range()
        for t in 601...5400 { sample(t) }
        let settled = try range()
        // At 90 km/h and 6 L/h, a 35 L tank would take us 525 km.
        #expect(initial < firstLiter && firstLiter < settled)
        #expect(settled <= 525)
        #expect(525 - settled < (525 - firstLiter) / 2)
        sample(5401, speed: 0, rate: 1)
        sample(5402, speed: 0, rate: 1)
        let stopped = try range()
        #expect(stopped < settled && stopped > settled - 0.1)
        sample(5403, rate: nil)
        sample(5404)
        sample(5470)
        #expect(try range() == stopped)
    }

    @Test func smoothingTracksFuelBurnAndAcceptsRefillsAndEmptyImmediately() throws {
        let start = Date.now
        var estimate = RangeEstimate()
        func tank(_ remaining: Double?, _ second: Int, used: Double = 0) -> Double? {
            estimate.updateTank(
                remaining: remaining, capacity: 70,
                measuredAt: start.addingTimeInterval(Double(second)), consumed: used)
        }
        #expect(tank(35, 0) == 35)
        #expect(tank(35, 0, used: 0.01) == 34.99)
        let bounce = try #require(tank(37, 1))
        #expect(bounce > 34.99 && bounce < 35.1)
        #expect(tank(65, 2) == 65)
        #expect(tank(6, 3) == 6)
        #expect(tank(3, 4) == 3)
        #expect(tank(0, 5) == 0)
        #expect(tank(nil, 6) == nil)
        #expect(tank(4, 7) == 4)
        #expect(tank(9, 70) == 9)
    }

    @Test func idleOrZeroFlowAloneCannotReplaceTheRating() throws {
        for (speed, rate) in [(0.0, 1.0), (100.0, 0.0)] {
            var trip = Trip()
            var estimate = RangeEstimate()
            let initial = try #require(estimate.kilometers(remaining: 56, vehicle: .camry))
            for second in 0...90 {
                estimate.learn(
                    trip.sample(
                        speed: speed, rate: rate, at: Date(timeIntervalSince1970: Double(second))))
                #expect(estimate.kilometers(remaining: 56, vehicle: .camry) == initial)
            }
        }
    }

    @Test func vehicleSelectionAndSessionIsolation() {
        let defaults = storage.defaults
        let session = VehicleSession(defaults: defaults, source: .obd)
        #expect(session.vehicle.tankLiters == nil)
        session.selectVehicle(.camry)
        #expect(Preferences.load(from: defaults).vehicle?.tankLiters == 70)
        session.select(.simulation)
        #expect(session.supported.contains(.estimatedRange))
        session.select(.obd)
        #expect(session.readings.isEmpty)
        #expect(session.supported.isEmpty)
        session.activate()
        #expect(session.state == .offline)
    }

    @Test func cityRangeStartsImmediatelyAndResetDoesNotRefillOrForget() throws {
        let session = VehicleSession(defaults: storage.defaults, source: .simulation)
        defer { session.stop() }
        session.activate()
        let start = try #require(session.readings[.speed]?.updatedAt)
        let initial = try #require(session.readings[.fuelRemaining]?.value)
        #expect(session.rangeBasis == .rated)
        #expect(session.readings[.estimatedRange]?.value != nil)
        for second in 1...128 {
            let t = Double(second)
            session.sampleSimulation(seconds: t, at: start.addingTimeInterval(t))
        }
        let remaining = try #require(session.readings[.fuelRemaining]?.value)
        let spent = try #require(session.readings[.tripFuel]?.value)
        let range = try #require(session.readings[.estimatedRange]?.value)
        #expect(abs(initial - remaining - spent) < 0.00001)
        #expect(range > 0)
        #expect(session.rangeBasis == .learning)
        session.preferences.drive = .idle
        session.sampleSimulation(seconds: 129, at: start.addingTimeInterval(129))
        #expect(session.gear == .park)
        let parked = try #require(session.readings[.fuelRemaining]?.value)
        let parkedRange = try #require(session.readings[.estimatedRange]?.value)
        #expect(parked < remaining)
        session.resetTrip()
        #expect(session.readings[.estimatedRange]?.value == parkedRange)
        session.sampleSimulation(seconds: 130, at: start.addingTimeInterval(130))
        #expect(session.readings[.fuelRemaining]?.value == parked)
        #expect(session.readings[.estimatedRange]?.value == parkedRange)
    }

    @Test func ratedRangeNeedsCapacityAndLevelButLearningNeedsFlow() async throws {
        let session = VehicleSession(defaults: storage.defaults, source: .obd)
        defer { session.stop() }
        for hasFlow in [false, true] {
            session.stop()
            session.selectVehicle(.generic)
            let reader = OBDReader { request in
                switch request.text {
                case "0100": return "7E8 06 41 00 00 08 00 01"
                case "0120": return "7E8 06 41 20 00 02 00 01"
                case "0140":
                    return hasFlow ? "7E8 06 41 40 00 00 00 04" : "7E8 06 41 40 00 00 00 00"
                case "010D": throw ConnectionIssue.interrupted
                default: return "OK"
                }
            }
            await #expect(throws: ConnectionIssue.interrupted) {
                try await session.poll(using: reader)
            }
            #expect(!session.supported.contains(.estimatedRange))
            #expect(!session.supported.contains(.fuelRemaining))
            #expect(!session.supported.contains(.fillCost))
            #expect(session.supported.contains(.fuel))
            session.selectVehicle(.camry)
            #expect(session.supported.contains(.fuelRemaining))
            #expect(session.supported.contains(.fillCost))
            #expect(session.supported.contains(.estimatedRange))
            #expect(session.supported.contains(.economy) == hasFlow)
            #expect(session.readings[.estimatedRange]?.value == nil)
            session.recordSensor(.fuel, value: 50)
            #expect(session.readings[.estimatedRange]?.value != nil)
            #expect(session.readings[.fillCost]?.value == nil)
            session.preferences.pricePerLiter = 1.25
            #expect(session.readings[.fillCost]?.value == 43.75)
            session.resetTrip()
            #expect(session.readings[.fillCost]?.value == 43.75)
            session.recordSensor(.fuel, value: 100)
            #expect(session.readings[.fillCost]?.value == 0)
            session.recordSensor(.fuel, value: nil)
            #expect(session.readings[.estimatedRange]?.value == nil)
            #expect(session.readings[.fillCost]?.value == nil)
            session.preferences.pricePerLiter = nil
            session.selectVehicle(.generic)
            #expect(session.readings[.estimatedRange] == nil)
            #expect(session.readings[.fuelRemaining] == nil)
            #expect(session.readings[.fillCost] == nil)
        }
    }

    @Test func dashboardLayoutSurvivesUpgrade() throws {
        let decoder = JSONDecoder()
        let old = Data(
            #"{"widgets":["rpm","speed"],"appearance":"Dark","color":"Mint","units":"US","keepAwake":true,"drive":"City"}"#
                .utf8)
        var preferences = try decoder.decode(Preferences.self, from: old)
        #expect(preferences.widgets == [.gauge(.rpm), .gauge(.speed)])
        #expect(preferences.units == .us)
        #expect(preferences.temperatureOverride == nil)
        #expect(preferences.distanceOverride == nil)
        #expect(preferences.displayUnits() == .us)
        preferences.toggle(.estimatedRange)
        preferences.toggle(.fillCost)
        let data = try JSONEncoder().encode(preferences)
        let restored = try decoder.decode(Preferences.self, from: data)
        #expect(
            restored.widgets == [
                .gauge(.rpm), .gauge(.speed), .calculation(.estimatedRange),
                .calculation(.fillCost),
            ])
    }
}

extension RangeTests {
    @Test func tripTotalsDoNotRequireFuelLevelOrInterpolateGaps() throws {
        var trip = Trip()
        let start = Date.now
        for t in [0.0, 4, 8, 300] {
            trip.sample(speed: 90, rate: 9, at: start.addingTimeInterval(t))
        }
        #expect(abs(trip.distance - 0.2) < 0.0001)
        #expect(abs(trip.fuel - 0.02) < 0.0001)
        let economy = try #require(trip.economy)
        #expect(abs(Metric.economy.convert(economy, .us) - 23.52) < 0.01)
        trip.sample(speed: 90, rate: nil, at: start.addingTimeInterval(304))
        #expect(abs(trip.distance - 0.3) < 0.0001)
        #expect(trip.economy == economy)
        #expect(Trip.remaining(level: 50, capacity: 70) == 35)
        #expect(Trip.remaining(level: 50, capacity: nil) == nil)
    }

    @Test func costsShowOneCurrencySymbol() {
        let symbol = Locale.current.currencySymbol ?? "$"
        for units in [DisplayUnits.metric, .us] {
            for metric in [Metric.tripCost, .fillCost] {
                let cost = metric.format(12.34, units, includingUnit: true)
                #expect(metric.unit(units) == symbol)
                #expect(cost.components(separatedBy: symbol).count == 2)
                #expect(cost == metric.format(12.34, units))
                #expect(metric.format(nil, units, includingUnit: true) == "—")
            }
        }
        #expect(Metric.speed.format(50, .metric, includingUnit: true) == "50 km/h")
    }

    @Test func priceUsesSelectedUnitsAndAirflowIsAnEstimate() throws {
        var preferences = Preferences()
        preferences.units = .us
        preferences.fuelPrice = 3.785411784
        #expect(preferences.pricePerLiter == 1)
        preferences.units = .metric
        #expect(preferences.fuelPrice == 1)
        preferences.fuelPrice = -1
        #expect(preferences.pricePerLiter == nil)
        #expect(Trip.gasolineRate(airFlow: nil) == nil)
        #expect(Trip.gasolineRate(airFlow: -1) == nil)
        let flow = try #require(Trip.gasolineRate(airFlow: 14.7))
        #expect(abs(flow - 3600 / 745.0) < 0.001)
    }

    @Test func camryUsesAirflowOnlyIfFuelRateNotAdvertised() async throws {
        let session = VehicleSession(defaults: storage.defaults)
        defer { session.stop() }
        for reportsFuelRate in [false, true] {
            session.stop()
            session.selectVehicle(.generic)
            let reader = OBDReader { request in
                switch request.text {
                case "0100": return "7E8 06 41 00 00 09 00 01"
                case "0120": return "7E8 06 41 20 00 00 00 01"
                case "0140":
                    return reportsFuelRate ? "7E8 06 41 40 00 00 00 04" : "7E8 06 41 40 00 00 00 00"
                case "010D": throw ConnectionIssue.interrupted
                default: return "OK"
                }
            }
            await #expect(throws: ConnectionIssue.interrupted) {
                try await session.poll(using: reader)
            }
            #expect(!session.usesAirFlow)
            #expect(session.supported.contains(.tripDistance))
            #expect(session.supported.contains(.economy) == reportsFuelRate)
            session.selectVehicle(.camry)
            #expect(session.usesAirFlow != reportsFuelRate)
            #expect(
                session.supported.isSuperset(of: [.tripDistance, .tripCost, .tripFuel, .economy]))
            #expect(!session.supported.contains(.fuelRemaining))
            #expect(!session.supported.contains(.fillCost))
            #expect(!session.supported.contains(.estimatedRange))
        }
    }
}
