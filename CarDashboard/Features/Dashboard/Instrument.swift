import SwiftUI

extension Metric {
    func dashboardValue(_ value: Double?, _ units: DisplayUnits) -> String {
        guard let value else { return "—" }
        if self == .runTime {
            return Duration.seconds(value.rounded(.down)).formatted(
                .time(pattern: .hourMinuteSecond))
        }
        guard self == .rpm else { return format(value, units) }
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
    var limits = ReadingLimits()
    var level = ReadingLevel.normal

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
                let range = metric.definition.range
                let sample =
                    range.lowerBound + (range.upperBound - range.lowerBound)
                    * (Double(step) + 0.5) / Double(steps)
                let shade: GraphicsContext.Shading
                if on {
                    shade = level.color.map { .color($0) } ?? gradient
                } else if value != nil, limits.high != nil, let zone = limits.level(sample).color {
                    shade = .color(zone.opacity(0.54))
                } else {
                    shade = .color(.secondary.opacity(0.25))
                }
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: shade)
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
    var limits = ReadingLimits()
    var level = ReadingLevel.normal
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double? { metric.fraction(value, units) }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size.width
            let center = CGPoint(x: size * 0.5, y: size * 0.49)
            ZStack {
                DialScale(metric: metric, units: units, limits: limits)
                DialProgress(
                    color: color, dark: scheme == .dark,
                    position: fraction ?? 0, hasValue: value != nil,
                    limits: limits, scale: metric.definition.range
                )
                .animation(reduceMotion ? nil : .linear(duration: 0.22), value: fraction)
                VStack(spacing: -size * 0.012) {
                    AnimatedValue(metric.dashboardValue(value, units), value: value)
                        .foregroundStyle(level.color ?? .primary)
                        .font(.system(size: size * 0.267, weight: .semibold, design: .rounded))
                        .monospacedDigit()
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
                    Image(
                        systemName: level == .normal
                            ? metric.symbol : "exclamationmark.triangle.fill"
                    )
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
    let limits: ReadingLimits
    let scale: ClosedRange<Double>

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let diameter = size.width
            let center = CGPoint(x: diameter / 2, y: diameter * 0.49)
            let radius = diameter * 0.465
            func angle(_ fraction: Double) -> Angle { .degrees(140 + 260 * fraction) }
            func arc(from start: Double = 0, to fraction: Double) -> Path {
                Path { path in
                    path.addArc(
                        center: center, radius: radius,
                        startAngle: angle(start), endAngle: angle(fraction), clockwise: false)
                }
            }
            let accent = color.highlight
            let tint = color.tint
            let track = StrokeStyle(lineWidth: diameter * 0.038, lineCap: .round)
            if hasValue {
                context.stroke(arc(to: 1), with: .color(.secondary.opacity(0.16)), style: track)
                // High bands sit behind progress. Low bands stay on the ticks so an
                // empty tank can never look partly full.
                if let high = limits.high, high < scale.upperBound {
                    let span = scale.upperBound - scale.lowerBound
                    let warning = max(0, (high - limits.margin - scale.lowerBound) / span)
                    let boundary = max(0, (high - scale.lowerBound) / span)
                    // One stroke keeps rounded caps at the ends only. Put the gradient
                    // seam in the gap at the bottom of the dial.
                    let seam = Angle.degrees(90)
                    let split = (angle(boundary) - seam).degrees / 360
                    let red = Color.red.opacity(0.72)
                    let warningColor = warning < boundary ? Color.orange.opacity(0.55) : red
                    let zones = Gradient(stops: [
                        .init(color: warningColor, location: 0),
                        .init(color: warningColor, location: split),
                        .init(color: red, location: split),
                        .init(color: red, location: 1),
                    ])
                    context.stroke(
                        arc(from: warning, to: 1),
                        with: .conicGradient(zones, center: center, angle: seam), style: track)
                }
            }
            if hasValue {
                context.drawLayer { glow in
                    if dark {
                        glow.addFilter(
                            .shadow(color: accent.opacity(0.3), radius: diameter * 0.018))
                    }
                    // A zero-length arc has no cap. Keep its starting dot for a real zero.
                    if position == 0 {
                        let start = CGPoint(
                            x: center.x + radius * cos(angle(0).radians),
                            y: center.y + radius * sin(angle(0).radians))
                        let dot = CGRect(origin: start, size: .zero).insetBy(
                            dx: -track.lineWidth / 2, dy: -track.lineWidth / 2)
                        glow.fill(Path(ellipseIn: dot), with: .color(accent))
                        return
                    }
                    glow.stroke(
                        arc(to: position),
                        with: .conicGradient(
                            Gradient(colors: [accent, tint, tint, accent]),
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
    let limits: ReadingLimits

    var body: some View {
        Canvas { context, size in
            let diameter = size.width
            let scale = metric.scale(units)
            let divisions: Int
            switch metric {
            case .speed where units.distance == .kilometers: divisions = 12
            case .voltage: divisions = 9
            case .coolant: divisions = 7
            default: divisions = scale == 0...100 ? 10 : 8
            }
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
                let raw = metric.definition.range
                let color = limits.level(
                    raw.lowerBound + fraction * (raw.upperBound - raw.lowerBound)
                ).color
                var mark = Path()
                mark.move(to: point(fraction, 0.434))
                mark.addLine(to: point(fraction, major ? 0.394 : 0.415))
                context.stroke(
                    mark, with: .color(color ?? .primary.opacity(major ? 0.9 : 0.38)),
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
                        .foregroundColor(color ?? .primary.opacity(0.82))
                    context.draw(label, at: point(fraction, 0.349))
                }
            }
        }
    }
}
