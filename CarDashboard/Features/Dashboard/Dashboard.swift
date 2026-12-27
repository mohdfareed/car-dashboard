import SwiftUI

struct Dashboard: View {
    @Environment(VehicleSession.self) private var session
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var minimumTileHeight: CGFloat = 110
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
                    let largeCount = min(widgets.count, wide ? 2 : 1)
                    let layout =
                        side
                        ? AnyLayout(HStackLayout(spacing: 12))
                        : AnyLayout(VStackLayout(spacing: 12))
                    let width = min(wide || side ? 1000 : 520, max(1, proxy.size.width - 32))
                    let height = proxy.size.height
                    let columns = typeSize.isAccessibilitySize || width < 300 ? 1 : (wide ? 3 : 2)
                    let cardHeight = max(minimumTileHeight, min(118, height * 0.176))
                    let rows = min(
                        wide ? 1 : 2, (widgets.count - largeCount + columns - 1) / columns)
                    let room = height - 16 - CGFloat(rows) * (cardHeight + 12)
                    let ratio = DashboardTile.largeHeightRatio
                    // Keep both rows aligned when a short window constrains the dial.
                    let largeWidth =
                        side
                        ? min(width * 0.43, max(210, (height - 8) / ratio))
                        : largeCount == 2 ? (width - 12) / 2 : min(width, 520)
                    let largeHeight =
                        side ? largeWidth * ratio : min(largeWidth * ratio, max(216, room))

                    ScrollView {
                        layout {
                            HStack(spacing: 12) {
                                ForEach(widgets.prefix(largeCount)) { widget in
                                    DashboardTile(widget: widget, large: true) {
                                        sheet = .detail(widget.metric)
                                    }
                                    .frame(width: largeWidth, height: largeHeight)
                                }
                            }
                            if widgets.count > largeCount {
                                LazyVGrid(
                                    columns: Array(
                                        repeating: GridItem(.flexible(), spacing: 12),
                                        count: columns), spacing: 12
                                ) {
                                    ForEach(widgets.dropFirst(largeCount)) { widget in
                                        DashboardTile(widget: widget, large: false) {
                                            sheet = .detail(widget.metric)
                                        }
                                        .frame(height: cardHeight)
                                    }
                                }
                            }
                        }
                        .frame(width: width)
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
