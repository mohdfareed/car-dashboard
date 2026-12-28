import SwiftUI

struct MaintenanceView: View {
    @Environment(VehicleSession.self) private var session
    @State private var months = 6
    @State private var confirmation: Action?

    private enum Action {
        case changed(SavedVehicle?)
        case stop(SavedVehicle)
        case counter(SavedVehicle)
        var title: String {
            switch self {
            case .changed: "Reset oil reminder?"
            case .stop: "Remove calendar reminder?"
            case .counter: "Does the distance match your records?"
            }
        }
    }

    var body: some View {
        let reminder = session.oilReminder
        let saved = session.savedVehicle
        let simulation = session.state == .simulation
        Form {
            Section {
                if let alarm = reminder.stage(at: .now) {
                    Label(alarm.sign.name, systemImage: alarm.sign.symbol)
                        .foregroundStyle(alarm.sign.level.color ?? .orange)
                }
                if let changed = reminder.changed {
                    LabeledContent(
                        "Last confirmed change",
                        value: changed.formatted(date: .abbreviated, time: .omitted))
                }
                if let due = reminder.dueDate {
                    LabeledContent(
                        "Calendar reminder",
                        value: due.formatted(date: .abbreviated, time: .omitted)
                    )
                    .accessibilityIdentifier("calendarReminder")
                }
                if let miles = reminder.counterMiles {
                    LabeledContent(
                        "Since counter reset", value: OilReminder.distance(miles, in: session.units)
                    )
                } else if session.canUseServiceCounter && saved?.usesOilCounter == true {
                    Text("Waiting for a reading in Park.").foregroundStyle(.secondary)
                }
                if reminder.dueDate == nil && reminder.counterMiles == nil
                    && !(session.canUseServiceCounter && saved?.usesOilCounter == true)
                {
                    Text("No oil reminder set").foregroundStyle(.secondary)
                }
            } header: {
                Text("Engine oil")
            } footer: {
                if simulation {
                    Text("Simulation only. Changes disappear when you leave Simulation.")
                } else if saved == nil {
                    Text("Connect to a vehicle with a verified VIN to manage its reminder.")
                } else {
                    Text(
                        "A counter reset doesn’t prove the oil was changed. Follow the service schedule for your vehicle."
                    )
                }
            }

            if let saved, session.canUseServiceCounter {
                Section {
                    if saved.usesOilCounter == true {
                        Button("Stop Using Counter") { session.useOilCounter(false, for: saved) }
                    } else if let miles = session.serviceCounterMiles {
                        LabeledContent(
                            "Estimated distance since reset",
                            value: OilReminder.distance(miles, in: session.units))
                        Button("Confirm Counter") { confirmation = .counter(saved) }
                    } else {
                        Text("Check the counter in Vehicle Discovery while parked.")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Vehicle Counter")
                } footer: {
                    Text(
                        "Experimental. Use only after comparing the distance with your own records. A confirmed counter is checked in Park and follows the vehicle’s resets."
                    )
                }
            }
            if saved != nil || simulation {
                Section {
                    if !simulation {
                        Picker("Remind me in", selection: $months) {
                            ForEach(1...12, id: \.self) { count in
                                Text(DurationFormatter.months(count)).tag(count)
                            }
                        }
                    }
                    Button("Mark Oil Changed Today") { confirmation = .changed(saved) }
                        .accessibilityIdentifier("markOilChanged")
                    if let saved, reminder.dueDate != nil {
                        Button("Remove Calendar Reminder", role: .destructive) {
                            confirmation = .stop(saved)
                        }
                    }
                } header: {
                    Text("Optional Calendar Reminder")
                } footer: {
                    Text(
                        "When connected, the app shows a reminder two weeks before the due date and again when it’s due. Enable notifications in Alarms if you want a banner."
                    )
                }
            }
            if session.history.unavailable && !simulation {
                Text("Vehicle history is unavailable. Changes may not be saved.")
            }
        }
        .navigationTitle("Maintenance")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: saved?.key, initial: true) {
            months = saved?.oilIntervalMonths ?? 6
            confirmation = nil
        }
        .alert(confirmation?.title ?? "", item: $confirmation) { action in
            switch action {
            case .changed(let vehicle):
                Button("Reset Reminder") { session.markOilChanged(for: vehicle, months: months) }
            case .stop(let vehicle):
                Button("Remove", role: .destructive) { session.removeOilReminder(for: vehicle) }
            case .counter(let vehicle):
                Button("Use Counter") { session.useOilCounter(true, for: vehicle) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            switch action {
            case .changed:
                Text(
                    "This records today’s oil change and resets the app’s calendar reminder for \(DurationFormatter.months(months)). It won’t reset the vehicle’s counter or clear its warnings."
                )
            case .stop:
                Text(
                    "This removes the app’s oil change date and reminder. The vehicle counter is unchanged."
                )
            case .counter:
                Text(
                    "Only confirm if you know when the vehicle counter was reset. This enables mileage reminders for this car."
                )
            }
        }
    }
}

private enum DurationFormatter {
    static func months(_ count: Int) -> String { count == 1 ? "1 month" : "\(count) months" }
}
