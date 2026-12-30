import Foundation

/// A vehicle counter reset and an owner-confirmed service are independent facts.
struct OilReminder {
    var changed: Date?
    var months: Int?
    var counterMiles: Int?
    var interval: (soon: Int, due: Int)?

    // The candidate counter advances in 100-mile steps.
    static func distance(_ miles: Int, in units: DisplayUnits) -> String {
        let distance = Metric.tripDistance.convert(Double(miles) * 1.609344, units)
        return "About \(Int(distance.rounded()).formatted()) \(Metric.tripDistance.unit(units))"
    }

    var dueDate: Date? {
        guard let changed, let months else { return nil }
        return Calendar.current.date(byAdding: .month, value: months, to: changed)
    }

    func stage(at now: Date) -> VehicleAlert? {
        var soon = false
        if let miles = counterMiles, let interval {
            if miles >= interval.due { return .serviceDue }
            soon = miles >= interval.soon
        }
        if let dueDate {
            let calendar = Calendar.current
            let days =
                calendar.dateComponents(
                    [.day], from: calendar.startOfDay(for: now),
                    to: calendar.startOfDay(for: dueDate)
                ).day ?? Int.max
            if days <= 0 { return .serviceDue }
            if days <= 14 { soon = true }
        }
        return soon ? .serviceSoon : nil
    }
}

extension VehicleSession {
    var oilReminder: OilReminder {
        if state == .simulation {
            return OilReminder(
                changed: simulatedOilChange, months: 6,
                counterMiles: simulatedGenerated && simulatedOilChange == nil ? 4600 : nil,
                interval: vehicle.profile.oilReminderMiles)
        }
        return OilReminder(
            changed: savedVehicle?.oilChangedAt, months: savedVehicle?.oilIntervalMonths,
            counterMiles: (viewingSaved || canUseServiceCounter)
                && savedVehicle?.usesOilCounter == true
                ? serviceCounterMiles : nil,
            interval: vehicle.profile.oilReminderMiles)
    }

    func evaluateService(at now: Date = .now) {
        let reminder = oilReminder
        let stage = reminder.stage(at: now)
        // An unread counter is not evidence of a reset.
        let complete =
            !canUseServiceCounter || savedVehicle?.usesOilCounter != true
            || reminder.counterMiles != nil
        recordAlert(.serviceSoon, stage == .serviceSoon ? 1 : 0, complete: complete)
        recordAlert(.serviceDue, stage == .serviceDue ? 1 : 0, complete: complete)
    }

    func markOilChanged(for saved: SavedVehicle?, months: Int, at date: Date = .now) {
        guard (1...12).contains(months) else { return }
        if state == .simulation, saved == nil {
            simulatedOilChange = date
        } else {
            guard !isSimulation, let saved, saved === savedVehicle else { return }
            saved.oilChangedAt = date
            saved.oilIntervalMonths = months
            history.save()
        }
        evaluateService(at: date)
        captureSnapshot()
    }

    var canUseServiceCounter: Bool {
        state == .live && savedVehicle != nil && identity.vin?.vehicle == vehicle
            && capabilities.serviceCounter
            && vehicle.profile.oilReminderMiles != nil
    }

    func useOilCounter(_ enabled: Bool, for saved: SavedVehicle) {
        guard canUseServiceCounter, saved === savedVehicle, !enabled || serviceCounterMiles != nil
        else { return }
        saved.usesOilCounter = enabled
        history.save()
        evaluateService()
        captureSnapshot()
    }

    func removeOilReminder(for saved: SavedVehicle) {
        guard !isSimulation, saved === savedVehicle else { return }
        saved.oilChangedAt = nil
        saved.oilIntervalMonths = nil
        history.save()
        evaluateService()
        captureSnapshot()
    }
}
