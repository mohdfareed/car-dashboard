import SwiftUI

extension Metric {
    func dashboardValue(_ value: Double?, _ units: DisplayUnits) -> String {
        guard self == .rpm, let value, value.rounded() >= 1_000 else {
            return format(value, units)
        }
        // Match the tachometer ticks while keeping small changes at idle visible.
        return (value / 1_000).formatted(.number.precision(.fractionLength(1))) + "k"
    }

    fileprivate func fraction(_ value: Double?, _ units: DisplayUnits) -> Double? {
        guard let value else { return nil }
        let range = scale(units)
        let position =
            (convert(value, units) - range.lowerBound) / (range.upperBound - range.lowerBound)
        return min(1, max(0, position))
    }
}

struct GaugeBar: View {
    let metric: Metric
    let value: Double?
    let units: DisplayUnits
    let color: DialColor

    var body: some View {
        let position = metric.fraction(value, units) ?? 0
        Canvas { context, size in
            let steps = 28
            let width = (size.width + 2) / CGFloat(steps)
            let gradient = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [color.tint, color.highlight]),
                startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
            for step in 0..<steps {
                let rect = CGRect(
                    x: CGFloat(step) * width, y: 0, width: max(1, width - 2), height: size.height)
                let on = Double(step) < position * Double(steps)
                context.fill(
                    Path(roundedRect: rect, cornerRadius: 1.5),
                    with: on ? gradient : .color(.secondary.opacity(0.25)))
            }
        }
        .frame(height: 6)
    }
}

struct Instrument: View {
    static let heightRatio: CGFloat = 0.87

    let metric: Metric
    let value: Double?
    let units: DisplayUnits
    let color: DialColor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double? { metric.fraction(value, units) }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size.width
            let center = CGPoint(x: size * 0.5, y: size * 0.49)
            ZStack {
                DialScale(metric: metric, units: units)
                DialProgress(
                    color: color, dark: scheme == .dark,
                    position: fraction ?? 0, hasValue: value != nil
                )
                .animation(reduceMotion ? nil : .linear(duration: 0.22), value: fraction)
                VStack(spacing: -size * 0.012) {
                    AnimatedValue(metric.dashboardValue(value, units), value: value)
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
                Label {
                    Text(metric.name)
                } icon: {
                    Image(systemName: metric.symbol)
                        .foregroundStyle(scheme == .dark ? color.highlight : color.tint)
                }
                .font(.system(size: size * 0.051, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: size * 0.56)
                .position(x: center.x, y: size * 0.803)
            }
        }
        .aspectRatio(1 / Self.heightRatio, contentMode: .fit)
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
            func arc(to fraction: Double) -> Path {
                Path { path in
                    path.addArc(
                        center: center, radius: diameter * 0.465,
                        startAngle: angle(0), endAngle: angle(fraction), clockwise: false)
                }
            }
            let accent = color.highlight
            let track = StrokeStyle(lineWidth: diameter * 0.038, lineCap: .round)
            if hasValue {
                context.stroke(arc(to: 1), with: .color(.secondary.opacity(0.16)), style: track)
            }
            if hasValue && position > 0 {
                context.drawLayer { glow in
                    if dark {
                        glow.addFilter(
                            .shadow(color: accent.opacity(0.3), radius: diameter * 0.018))
                    }
                    glow.stroke(
                        arc(to: position),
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
                mark.move(to: point(fraction, 0.434))
                mark.addLine(to: point(fraction, major ? 0.394 : 0.415))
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
                    context.draw(label, at: point(fraction, 0.349))
                }
            }
        }
    }
}
