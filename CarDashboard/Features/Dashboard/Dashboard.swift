import SwiftUI

struct Dashboard: View {
    @Environment(VehicleSession.self) private var session
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheet: Panel?

    private enum Panel: Identifiable {
        case editor, connection
        case detail(Metric)
        case diagnostics, warnings
        var id: String {
            switch self {
            case .editor: "editor"
            case .connection: "connection"
            case .detail(let metric): metric.rawValue
            case .diagnostics: "diagnostics"
            case .warnings: "warnings"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if session.state == .offline || session.state == .connecting
                || session.state == .detecting
            {
                ContentUnavailableView {
                    Label(session.connectionTitle, systemImage: "car.side.fill")
                } description: {
                    Text(
                        session.issue?.localizedDescription
                            ?? (session.adapterID == nil
                                ? "Turn on the ignition and select your adapter to get started."
                                : "Keep the ignition on and your adapter nearby."))
                } actions: {
                    Button(session.adapter.devices.isEmpty ? "Adapter Details" : "Choose Adapter") {
                        sheet = .connection
                    }
                    .buttonStyle(.glassProminent)
                    Button("Try Simulation") { session.select(.simulation) }
                }
            } else {
                GeometryReader { proxy in
                    let widgets = session.preferences.widgets
                    let wide =
                        proxy.size.width >= 680 && proxy.size.height >= 320
                        && !typeSize.isAccessibilitySize
                    let side =
                        proxy.size.width >= 530 && proxy.size.height < 320
                        && !typeSize.isAccessibilitySize
                    let dials = min(widgets.count, wide ? 2 : 1)
                    let layout =
                        side
                        ? AnyLayout(HStackLayout(spacing: 14))
                        : AnyLayout(VStackLayout(spacing: 12))
                    let width = max(1, proxy.size.width - 32)
                    let height = proxy.size.height
                    let columns = typeSize.isAccessibilitySize || width < 300 ? 1 : (wide ? 3 : 2)
                    let cardHeight = min(118, max(86, height * 0.176))
                    let rows = min(wide ? 1 : 2, (widgets.count - dials + columns - 1) / columns)
                    let room = height - 16 - CGFloat(rows) * (cardHeight + 12)
                    let maxWidth = (width - 16 * CGFloat(dials - 1)) / CGFloat(dials)
                    let dialWidth =
                        side
                        ? min(width * 0.43, max(210, (height - 8) / 0.87))
                        : min(maxWidth, max(248, room / 0.87), 520)

                    ScrollView {
                        layout {
                            HStack(spacing: 16) {
                                ForEach(widgets.prefix(dials)) { widget in
                                    WidgetButton(widget: widget, large: true) {
                                        sheet = .detail(widget.metric)
                                    }
                                    .frame(width: dialWidth)
                                }
                            }
                            if widgets.count > dials {
                                LazyVGrid(
                                    columns: Array(
                                        repeating: GridItem(.flexible(), spacing: 12),
                                        count: columns), spacing: 12
                                ) {
                                    ForEach(widgets.dropFirst(dials)) { widget in
                                        WidgetButton(widget: widget, large: false) {
                                            sheet = .detail(widget.metric)
                                        }
                                        .frame(minHeight: cardHeight)
                                    }
                                }
                                .frame(maxWidth: 1000)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: max(0, height - 16))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: session.state)
        .background {
            let color = session.preferences.color.tint
            ZStack {
                Color(uiColor: .systemGroupedBackground)
                RadialGradient(
                    colors: [color.opacity(scheme == .dark ? 0.075 : 0.12), .clear],
                    center: UnitPoint(x: 0.5, y: 0.15), startRadius: 0, endRadius: 510)
            }
            .ignoresSafeArea()
        }
        .sheet(item: $sheet) { panel in
            NavigationStack {
                Group {
                    switch panel {
                    case .editor: WidgetEditor()
                    case .connection: ConnectionView()
                    case .detail(let metric): ReadingDetail(metric: metric)
                    case .diagnostics: TroubleCodesView()
                    case .warnings: WarningLightsView()
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", systemImage: "checkmark") { sheet = nil }
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                sheet = .connection
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(session.vehicle.name)
                            .font(.title3.bold())
                            .minimumScaleFactor(0.75)
                        Image(systemName: "chevron.down")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                    }
                    SourceLabel()
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("connection")
            Spacer(minLength: 0)
            if let lights = session.warningLights, lights.active {
                Button {
                    sheet = .warnings
                } label: {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            if lights.abs { Image(systemName: "abs.brakesignal") }
                            if lights.slip { Image(systemName: "car.rear.and.tire.marks") }
                            if lights.brake { Image(systemName: "exclamationmark.brakesignal") }
                            if lights.airbag == true {
                                Image(systemName: "figure.seated.side.left.airbag.on")
                            }
                        }
                        .fixedSize()
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .foregroundStyle(.orange)
                    .font(.title3)
                    .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Warning lights")
                .accessibilityIdentifier("activeWarnings")
            }
            if session.diagnostics.readiness?.checkEngine == true {
                Button("Check engine", systemImage: "engine.combustion.fill") {
                    sheet = .diagnostics
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(.orange)
                .font(.title2)
                .frame(minWidth: 44, minHeight: 44)
            }
            Button("Edit Dashboard", systemImage: "square.grid.2x2") { sheet = .editor }
                .labelStyle(.iconOnly)
                .font(.title3)
                .buttonStyle(.glass)
                .controlSize(.large)
                .accessibilityIdentifier("editDashboard")
        }
        .padding(.horizontal, widthClass == .regular ? 36 : 22)
        .padding(.top, widthClass == .regular ? 24 : 12)
        .padding(.bottom, 6)
    }
}

private struct WidgetButton: View {
    @Environment(VehicleSession.self) private var session
    let widget: DashboardWidget
    let large: Bool
    let action: () -> Void
    private var metric: Metric { widget.metric }

    var body: some View {
        let units = session.units
        let color = session.preferences.color
        let value = session.readings[metric]?.value
        Button(action: action) {
            switch widget {
            case .gear, .tires:
                let card = VehicleTile(metric: metric, large: large)
                if large { card.aspectRatio(1 / 0.87, contentMode: .fit) } else { card }
            case .calculation:
                let card = CalculationWidget(
                    metric: metric, large: large, value: value, units: units)
                if large { card.aspectRatio(1 / 0.87, contentMode: .fit) } else { card }
            case .gauge(let measurement):
                if large {
                    Instrument(
                        metric: measurement, value: value, units: units, color: color)
                } else {
                    MiniInstrument(
                        metric: measurement, value: value, units: units, color: color)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(metric.name)
        .accessibilityValue(
            accessibleValue(value, units: units)
        )
        .accessibilityIdentifier("widget.\(metric.rawValue)")
    }

    private func accessibleValue(_ value: Double?, units: DisplayUnits) -> String {
        if metric == .gear { return session.gear?.name ?? "Unavailable" }
        if metric == .tirePressure {
            return session.tires?.summary(psi: units.usesPSI) ?? "Unavailable"
        }
        return value == nil ? "Unavailable" : metric.format(value, units, includingUnit: true)
    }
}

struct SourceLabel: View {
    @Environment(VehicleSession.self) private var session

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(
                    session.state == .live
                        ? Color.green : session.source == .simulation ? .accentColor : .secondary
                )
                .frame(width: 7, height: 7)
            Text(session.adapter.scanning ? "Searching" : session.state.rawValue)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(session.state == .simulation ? Color.accentColor : .secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct MiniInstrument: View {
    let metric: Metric
    let value: Double?
    let units: DisplayUnits
    let color: DialColor
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: metric.symbol)
                    .foregroundStyle(scheme == .dark ? color.highlight : color.tint)
                Text(metric == .transmissionTemperature ? "ATF temp" : metric.name)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .font(.subheadline.weight(.medium))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                AnimatedValue(metric.format(value, units), value: value)
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                Text(metric.unit(units))
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            let range = metric.scale(units)
            let position =
                value.map {
                    (metric.convert($0, units) - range.lowerBound)
                        / (range.upperBound - range.lowerBound)
                } ?? 0
            Canvas { context, size in
                let steps = 28
                let width = size.width / CGFloat(steps)
                for step in 0..<steps {
                    let rect = CGRect(
                        x: CGFloat(step) * width, y: 0, width: max(1, width - 2),
                        height: size.height)
                    let on = Double(step) < position * Double(steps)
                    context.fill(
                        Path(roundedRect: rect, cornerRadius: 1.5),
                        with: on
                            ? .linearGradient(
                                Gradient(colors: [color.tint, color.highlight]),
                                startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
                            : .color(.secondary.opacity(0.25)))
                }
            }
            .frame(height: 6)
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground).opacity(0.85),
            in: .rect(cornerRadius: 23)
        )
        .overlay { RoundedRectangle(cornerRadius: 23).stroke(.primary.opacity(0.06), lineWidth: 1) }
    }
}

private struct CalculationWidget: View {
    let metric: Metric
    @Environment(VehicleSession.self) private var session
    let large: Bool
    let value: Double?
    let units: DisplayUnits

    var body: some View {
        let fuel = session.readings[.fuel]?.value
        VStack(alignment: .leading, spacing: large ? 14 : 4) {
            Label(metric.name, systemImage: metric.symbol)
                .font(large ? .title2.weight(.medium) : .subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                AnimatedValue(metric.format(value, units), value: value)
                    .font(.system(size: large ? 76 : 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                if metric != .tripCost {
                    Text(metric.unit(units)).font(large ? .title : .headline)
                        .foregroundStyle(.secondary)
                }
            }
            if !session.supported.contains(metric) {
                Text("Unavailable").font(.caption)
            } else if value == nil {
                Text(
                    metric == .tripCost && session.preferences.pricePerLiter == nil
                        ? "Set a fuel price"
                        : metric == .estimatedRange ? "Estimating…" : "Waiting for data…"
                ).font(.caption)
            } else if metric != .fuelRemaining
                && (metric != .estimatedRange || session.rangeBasis != .driving)
            {
                Text(session.calculationCaption(metric)).font(.caption).foregroundStyle(.secondary)
            } else if let fuel {
                if large {
                    Label {
                        AnimatedValue("\(Metric.fuel.format(fuel, units))% remaining", value: fuel)
                    } icon: {
                        Image(systemName: "fuelpump.fill")
                    }
                }
                ProgressView(value: fuel, total: 100).tint(session.preferences.color.tint)
                    .accessibilityLabel("Fuel level")
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(large ? 24 : 12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 23))
    }
}
