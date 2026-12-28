import SwiftUI

struct WidgetEditor: View {
    @Environment(VehicleSession.self) private var session
    @State private var confirmReset = false

    var body: some View {
        let available = DashboardWidget.catalog.filter { widget in
            !session.preferences.widgets.contains(widget)
                && widget.metrics.contains(where: session.offers)
        }
        List {
            Section {
                ForEach(session.preferences.widgets) { widget in
                    row(widget, selected: true)
                }
                .onMove { offsets, destination in
                    session.preferences.widgets.move(fromOffsets: offsets, toOffset: destination)
                }
            } header: {
                Text("On Dashboard")
            } footer: {
                Text(
                    "Drag to rearrange tiles. The first tile is large. Wide windows show two large tiles."
                )
            }
            let calculated = available.filter { $0.metric.isCalculated }
            if !calculated.isEmpty {
                Section("Calculated") { ForEach(calculated) { row($0, selected: false) } }
            }
            ForEach(Category.allCases, id: \.self) { category in
                let tiles = available.filter {
                    !$0.metric.isCalculated && $0.metric.definition.category == category
                }
                if !tiles.isEmpty {
                    Section(category.title(for: session.vehicle)) {
                        ForEach(tiles) { widget in row(widget, selected: false) }
                    }
                }
            }
            Button("Reset Dashboard", role: .destructive) { confirmReset = true }
                .confirmationDialog("Restore the original tiles?", isPresented: $confirmReset) {
                    Button("Reset Dashboard", role: .destructive) {
                        session.preferences.widgets = Preferences.initialWidgets
                    }
                }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Edit Dashboard")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ widget: DashboardWidget, selected: Bool) -> some View {
        let metric = widget.metric
        let supported = widget.metrics.contains(where: session.supported.contains)
        return Button {
            withAnimation { session.preferences.toggle(metric) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: selected ? "minus.circle.fill" : "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(selected ? Color.red : .green)
                VStack(alignment: .leading) {
                    Text(widget.name)
                    if metric.isVehicleSpecific && !session.offers(metric) {
                        Text("Requires a compatible vehicle and adapter").font(.caption)
                            .foregroundStyle(
                                .secondary)
                    } else if metric.isVehicleSpecific && session.state == .live
                        && !supported
                    {
                        Text("No reading yet").font(.caption).foregroundStyle(.secondary)
                    } else if session.state == .live && !supported {
                        Text("Unavailable on this vehicle").font(.caption).foregroundStyle(
                            .secondary)
                    } else if case .pair(let first, let second) = widget {
                        Text("\(widget.label(for: first)) · \(widget.label(for: second))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if widget.metrics.count == 1 || widget.isBankPair {
                    Text(metric.unit(session.units)).foregroundStyle(.secondary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(selected && session.preferences.widgets.count == 1)
        .accessibilityLabel("\(selected ? "Remove" : "Add") \(widget.name)")
        .accessibilityIdentifier("toggle.\(metric.rawValue)")
    }
}
