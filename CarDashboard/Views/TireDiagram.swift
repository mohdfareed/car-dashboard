import SwiftUI

/// The axles represent known positions only. Until assignment the ECU reports numbered slots.
struct TireDiagram: View {
    let sample: TireSample
    let units: DisplayUnits
    var compact = false
    var color = Color.accentColor
    var lowLimit: Double?

    private func isLow(_ sensor: TireSample.Sensor) -> Bool {
        guard let limit = lowLimit, let value = sensor.kPa else { return false }
        return value < limit
    }

    var body: some View {
        Group {
            if let wheels = sample.wheels {
                GeometryReader { proxy in
                    let height = min(proxy.size.height, proxy.size.width * 0.64)
                    let width = min(proxy.size.width * (compact ? 0.36 : 0.4), height * 0.95)
                    HStack(spacing: compact ? 4 : 10) {
                        side(wheels[0], wheels[2])
                        axles(wheels, width: width, height: height)
                        side(wheels[1], wheels[3])
                    }
                    .frame(height: height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                // Wheel positions are physical, regardless of the system language.
                .environment(\.layoutDirection, .leftToRight)
            } else if compact {
                if let low = sample.sensors.filter(isLow).compactMap(\.kPa).min() {
                    Label(
                        Metric.tirePressure.format(low, units),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.headline).foregroundStyle(.red)
                } else {
                    Text(
                        sample.pressures.count == 1
                            ? "1 sensor" : "\(sample.pressures.count) sensors"
                    )
                    .font(.headline)
                }
            } else {
                VStack(spacing: 4) {
                    ForEach(sample.sensors) { sensor in
                        HStack {
                            Text("Sensor \(sensor.id)").foregroundStyle(.secondary)
                            Spacer()
                            Text(sensor.pressure(units.pressure)).font(.headline)
                                .foregroundStyle(isLow(sensor) ? Color.red : .primary)
                            if let temperature = sensor.temperature(units.temperature) {
                                Text(temperature).foregroundStyle(.secondary)
                                    .frame(minWidth: 56, alignment: .trailing)
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sample.summary(units.pressure))
    }

    private func side(_ front: TireSample.Sensor, _ rear: TireSample.Sensor) -> some View {
        VStack(spacing: 0) {
            reading(front)
            Spacer(minLength: 2)
            reading(rear)
        }
        .frame(maxWidth: .infinity)
    }

    private func reading(_ sensor: TireSample.Sensor) -> some View {
        VStack(spacing: 0) {
            Text(sensor.pressure(units.pressure))
                .foregroundStyle(isLow(sensor) ? Color.red : .primary)
                .font(
                    .system(compact ? .headline : .largeTitle, design: .rounded, weight: .semibold)
                )
                .contentTransition(.numericText())
            if !compact, let temperature = sensor.temperature(units.temperature) {
                Text(temperature).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func axles(_ wheels: [TireSample.Sensor], width: CGFloat, height: CGFloat) -> some View
    {
        let wheel = width * 0.22
        let length = min(height * 0.34, wheel * 2.3)
        let bar = max(2, wheel * 0.28)
        return ZStack {
            Path { path in
                for y in [length / 2, height - length / 2] {
                    path.move(to: CGPoint(x: wheel / 2, y: y))
                    path.addLine(to: CGPoint(x: width - wheel / 2, y: y))
                }
                path.move(to: CGPoint(x: width / 2, y: length / 2))
                path.addLine(to: CGPoint(x: width / 2, y: height - length / 2))
            }
            .stroke(.tertiary, lineWidth: bar)
            VStack(spacing: 0) {
                axle(wheels[0], wheels[1], wheel: wheel, length: length)
                Spacer(minLength: 0)
                axle(wheels[2], wheels[3], wheel: wheel, length: length)
            }
        }
        .frame(width: width, height: height)
    }

    private func axle(
        _ left: TireSample.Sensor, _ right: TireSample.Sensor, wheel: CGFloat, length: CGFloat
    ) -> some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: wheel * 0.35)
                .fill((isLow(left) ? Color.red : color).gradient).frame(
                    width: wheel, height: length)
            Spacer(minLength: 0)
            RoundedRectangle(cornerRadius: wheel * 0.35)
                .fill((isLow(right) ? Color.red : color).gradient).frame(
                    width: wheel, height: length)
        }
    }
}
