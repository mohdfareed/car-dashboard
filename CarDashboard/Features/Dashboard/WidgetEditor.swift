import SwiftUI

struct WidgetEditor: View {
    @Environment(VehicleSession.self) private var session
    @State private var confirmReset = false

    var body: some View {
        List {
            Section {
                ForEach(session.preferences.widgets) { widget in
                    row(widget.metric, selected: true)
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
            let calculated = Metric.calculated.filter {
                session.supported.contains($0)
                    && !session.preferences.widgets.contains(DashboardWidget($0))
            }
            if !calculated.isEmpty {
                Section("Calculated") { ForEach(calculated) { row($0, selected: false) } }
            }
            ForEach(Category.allCases, id: \.self) { category in
                let metrics = Metric.allCases.filter {
                    !$0.isCalculated && $0.definition.category == category
                        && session.offers($0)
                        && !session.preferences.widgets.contains(DashboardWidget($0))
                }
                if !metrics.isEmpty {
                    Section(category.title(for: session.vehicle)) {
                        ForEach(metrics) { metric in row(metric, selected: false) }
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

    private func row(_ metric: Metric, selected: Bool) -> some View {
        Button {
            withAnimation { session.preferences.toggle(metric) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: selected ? "minus.circle.fill" : "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(selected ? Color.red : .green)
                VStack(alignment: .leading) {
                    Text(metric.name)
                    if metric.isVehicleSpecific && !session.offers(metric) {
                        Text("Requires a compatible vehicle and adapter").font(.caption)
                            .foregroundStyle(
                                .secondary)
                    } else if metric.isVehicleSpecific && session.state == .live
                        && !session.supported.contains(metric)
                    {
                        Text("No reading yet").font(.caption).foregroundStyle(.secondary)
                    } else if session.state == .live && !session.supported.contains(metric) {
                        Text("Unavailable on this vehicle").font(.caption).foregroundStyle(
                            .secondary)
                    }
                }
                Spacer()
                Text(metric.unit(session.units)).foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(selected && session.preferences.widgets.count == 1)
        .accessibilityLabel("\(selected ? "Remove" : "Add") \(metric.name)")
        .accessibilityIdentifier("toggle.\(metric.rawValue)")
    }
}
