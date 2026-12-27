import SwiftUI

struct Instrument: View {
    let metric: Metric
    let value: Double?
    let units: DisplayUnits
    let color: DialColor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double? {
        guard let value else { return nil }
        let range = metric.scale(units)
        let position =
            (metric.convert(value, units) - range.lowerBound)
            / (range.upperBound - range.lowerBound)
        return min(1, max(0, position))
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size.width
            let center = CGPoint(x: size * 0.5, y: size * 0.49)
            ZStack {
                Circle()
                    .fill(
                        .radialGradient(
                            colors: [.clear, color.tint.opacity(scheme == .dark ? 0.055 : 0.075)],
                            center: .center, startRadius: size * 0.18, endRadius: size * 0.48)
                    )
                    .frame(width: size * 0.94, height: size * 0.94)
                    .mask(
                        LinearGradient(
                            colors: [.white, .clear], startPoint: .center, endPoint: .bottom
                        )
                    )
                    .position(center)
                DialScale(metric: metric, units: units)
                DialProgress(
                    color: color, dark: scheme == .dark,
                    position: fraction ?? 0, hasValue: value != nil
                )
                .animation(reduceMotion ? nil : .linear(duration: 0.22), value: fraction)
                VStack(spacing: -size * 0.012) {
                    AnimatedValue(metric.format(value, units), value: value)
                        .font(.system(size: size * 0.267, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .tracking(-size * 0.012)
                        .lineLimit(1)
                        .minimumScaleFactor(0.35)
                        .frame(width: size * 0.56)
                    Text(metric.unit(units))
                        .font(.system(size: size * 0.065, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .position(x: center.x, y: center.y - size * 0.012)
                Label(metric.name, systemImage: metric.symbol)
                    .font(.system(size: size * 0.051, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: size * 0.48)
                    .position(x: center.x, y: size * 0.803)
            }
        }
        .aspectRatio(1 / 0.87, contentMode: .fit)
    }
}

private struct DialProgress: View, Animatable {
    let color: DialColor
    let dark: Bool
    var position: Double
    let hasValue: Bool

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let diameter = size.width
            let center = CGPoint(x: diameter / 2, y: diameter * 0.49)
            func angle(_ fraction: Double) -> Angle { .degrees(140 + 260 * fraction) }
            func arc(_ from: Double, _ to: Double, _ radius: Double) -> Path {
                Path { path in
                    path.addArc(
                        center: center, radius: diameter * radius,
                        startAngle: angle(from), endAngle: angle(to), clockwise: false)
                }
            }
            let accent = color.highlight
            let track = StrokeStyle(lineWidth: diameter * 0.029, lineCap: .round)
            if hasValue {
                context.stroke(
                    arc(0, 1, 0.47), with: .color(.secondary.opacity(0.16)), style: track)
            }
            if hasValue && position > 0 {
                context.drawLayer { glow in
                    if dark {
                        glow.addFilter(
                            .shadow(color: accent.opacity(0.3), radius: diameter * 0.018))
                    }
                    glow.stroke(
                        arc(0, position, 0.47),
                        with: .conicGradient(
                            Gradient(colors: [accent, color.tint, color.tint, accent]),
                            center: center, angle: angle(0)), style: track)
                }
            }

        }
    }
}

// Tick labels don't need to be typeset on every frame of an arc animation.
private struct DialScale: View {
    let metric: Metric
    let units: DisplayUnits

    var body: some View {
        Canvas { context, size in
            let diameter = size.width
            let scale = metric.scale(units)
            let divisions = metric == .speed && units.distance == .kilometers ? 12 : 8
            let steps = divisions * 5
            func point(_ fraction: Double, _ radius: Double) -> CGPoint {
                let a = Angle.degrees(140 + 260 * fraction).radians
                return CGPoint(
                    x: diameter * (0.5 + cos(a) * radius),
                    y: diameter * (0.49 + sin(a) * radius))
            }
            for i in 0...steps {
                let fraction = Double(i) / Double(steps)
                let major = i.isMultiple(of: 5)
                var mark = Path()
                mark.move(to: point(fraction, 0.444))
                mark.addLine(to: point(fraction, major ? 0.404 : 0.425))
                context.stroke(
                    mark, with: .color(.primary.opacity(major ? 0.9 : 0.38)),
                    style: .init(lineWidth: diameter * (major ? 0.008 : 0.004), lineCap: .round))
                if major {
                    let tick = scale.lowerBound + fraction * (scale.upperBound - scale.lowerBound)
                    let number = metric == .rpm ? tick / 1000 : tick
                    let digits = scale.upperBound <= 2 ? 2 : 0
                    let text = number.formatted(
                        .number.grouping(.never).precision(.fractionLength(0...digits)))
                    let fontSize = min(0.046, 0.133 / Double(text.count))
                    let label = Text(metric == .rpm && number > 0 ? text + "k" : text)
                        .font(
                            .system(size: diameter * fontSize, weight: .semibold, design: .rounded)
                        )
                        .foregroundColor(.primary.opacity(0.82))
                    context.draw(label, at: point(fraction, 0.359))
                }
            }
        }
    }
}
