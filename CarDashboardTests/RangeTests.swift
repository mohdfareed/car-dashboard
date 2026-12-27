import Foundation
import Testing

@testable import CarDashboard

@MainActor
struct RangeTests {
    @Test func integratesFuelAndDistance() throws {
        var estimate = Trip()
        let start = Date.now
        func sample(_ second: Int, speed: Double? = 90, rate: Double? = 9, level: Double? = 50)
            -> Double?
        {
            estimate.sample(
                speed: speed, rate: rate, level: level, capacity: 70,
                at: start.addingTimeInterval(Double(second)))
        }
        #expect(sample(0) == nil)
        #expect(sample(3) == nil)
        let range = try #require(sample(6))
        #expect(abs(range - 350) < 0.001)
        #expect(abs(Metric.estimatedRange.convert(range, .us) - 217.48) < 0.01)
        let idle = try #require(sample(7, speed: 0, rate: 1))
        #expect(idle > 0 && idle < range)
        #expect(sample(8, rate: nil) == nil)
        #expect(sample(9) == nil)
        #expect(sample(15) == nil)
        #expect(sample(16, level: 0) == 0)
        #expect(sample(17, level: 101) == nil)
    }

    @Test func noEstimateFromIdleOrZeroFlow() {
        for (speed, rate) in [(0.0, 1.0), (100.0, 0.0)] {
            var estimate = Trip()
            for second in 0...30 {
                #expect(
                    estimate.sample(
                        speed: speed, rate: rate, level: 80, capacity: 70,
                        at: Date(timeIntervalSince1970: Double(second))) == nil)
            }
        }
    }

    @Test func vehicleSelectionAndSessionIsolation() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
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

    @Test func everyDecoderUsesCorrectScaleAndLength() throws {
        // A = 128, B = 0 makes the unsigned two-byte input 32768.
        let expected: [Metric: Double] = [
            .load: 12800 / 255, .coolant: 88, .shortTrim1: 0, .longTrim1: 0, .shortTrim2: 0,
            .longTrim2: 0,
            .fuelPressure: 384, .manifold: 128, .rpm: 8192, .speed: 128, .timing: 0, .intake: 88,
            .airFlow: 327.68, .throttle: 12800 / 255, .oxygen1: 0.64, .oxygen2: 0.64,
            .runTime: 32768, .milDistance: 32768, .purge: 12800 / 255, .fuel: 12800 / 255,
            .warmups: 128,
            .sinceClear: 32768, .vaporPressure: -8192, .barometric: 128, .lambda1: 1, .lambda2: 1,
            .catalyst1: 3236.8, .catalyst2: 3236.8, .voltage: 32.768,
            .absoluteLoad: 3_276_800 / 255,
            .commandedRatio: 1, .relativeThrottle: 12800 / 255, .ambient: 88, .pedal: 12800 / 255,
            .milTime: 32768, .sinceClearTime: 32768, .oil: 88, .fuelRate: 1638.4,
        ]
        for parameter in OBD.parameters {
            let metric = parameter.metric
            let length: Int
            switch metric {
            case .lambda1, .lambda2: length = 4
            case .rpm, .airFlow, .runTime, .milDistance, .sinceClear, .vaporPressure, .catalyst1,
                .catalyst2, .voltage, .absoluteLoad, .commandedRatio, .milTime, .sinceClearTime,
                .fuelRate:
                length = 2
            default: length = 1
            }
            var bytes = Array([UInt8(128), 0, 0, 0].prefix(length))
            let actual = try #require(parameter.decode(bytes))
            let target = try #require(expected[metric])
            #expect(abs(actual - target) < 0.00001, "\(metric)")
            bytes.removeLast()
            #expect(parameter.decode(bytes) == nil)
        }
    }
}

extension RangeTests {
    @Test func rangeRequiresVehicleCapacityAndAllInputs() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = VehicleSession(defaults: defaults, source: .obd)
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
            #expect(session.supported.contains(.fuel))
            session.selectVehicle(.camry)
            #expect(session.supported.contains(.fuelRemaining))
            #expect(session.supported.contains(.estimatedRange) == hasFlow)
            #expect((session.readings[.estimatedRange] != nil) == hasFlow)
            session.selectVehicle(.generic)
            #expect(session.readings[.estimatedRange] == nil)
            #expect(session.readings[.fuelRemaining] == nil)
        }
    }

    @Test func dashboardLayoutSurvivesUpgrade() throws {
        let decoder = JSONDecoder()
        let old = Data(
            #"{"widgets":["rpm","speed"],"appearance":"Dark","color":"Mint","units":"US","keepAwake":true,"drive":"City"}"#
                .utf8)
        var preferences = try decoder.decode(Preferences.self, from: old)
        #expect(preferences.widgets == [.gauge(.rpm), .gauge(.speed)])
        preferences.toggle(.estimatedRange)
        let data = try JSONEncoder().encode(preferences)
        let restored = try decoder.decode(Preferences.self, from: data)
        #expect(restored.widgets == [.gauge(.rpm), .gauge(.speed), .calculation(.estimatedRange)])
    }
}

extension RangeTests {
    @Test func tripTotalsDoNotRequireFuelLevelOrInterpolateGaps() throws {
        var trip = Trip()
        let start = Date.now
        for t in [0.0, 4, 8, 300] {
            let range = trip.sample(
                speed: 90, rate: 9, level: nil, capacity: 70, at: start.addingTimeInterval(t))
            #expect(range == nil)
        }
        #expect(abs(trip.distance - 0.2) < 0.0001)
        #expect(abs(trip.fuel - 0.02) < 0.0001)
        let economy = try #require(trip.economy)
        #expect(abs(Metric.economy.convert(economy, .us) - 23.52) < 0.01)
        trip.sample(
            speed: 90, rate: nil, level: 50, capacity: 70, at: start.addingTimeInterval(304))
        #expect(abs(trip.distance - 0.3) < 0.0001)
        #expect(trip.economy == economy)
        #expect(Trip.remaining(level: 50, capacity: 70) == 35)
        #expect(Trip.remaining(level: 50, capacity: nil) == nil)
    }

    @Test func tripCostShowsOneCurrencySymbol() {
        let symbol = Locale.current.currencySymbol ?? "$"
        for units in UnitSystem.allCases {
            let cost = Metric.tripCost.format(12.34, units, includingUnit: true)
            #expect(Metric.tripCost.unit(units) == symbol)
            #expect(cost.components(separatedBy: symbol).count == 2)
            #expect(cost == Metric.tripCost.format(12.34, units))
            #expect(Metric.tripCost.format(nil, units, includingUnit: true) == "—")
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
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = VehicleSession(defaults: defaults)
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
            #expect(!session.supported.contains(.estimatedRange))
        }
    }
}
