import Foundation
import UserNotifications

final class AlertNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AlertNotifications()

    private(set) var authorized = false

    func refresh() async -> UNAuthorizationStatus {
        let status = await UNUserNotificationCenter.current().notificationSettings()
            .authorizationStatus
        authorized = status == .authorized || status == .provisional
        return status
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func post(
        _ alert: VehicleAlert, message: String,
        completion: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        let content = UNMutableNotificationContent()
        content.title = alert.sign.name
        content.body = message
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "vehicle.\(alert.rawValue)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            Task { @MainActor in completion(error == nil) }
        }
    }
}
