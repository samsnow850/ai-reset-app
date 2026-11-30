import Foundation
import UserNotifications

enum NotificationManager {
    static func requestAuthorization() {
        Task {
            _ = try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    /// Rebuilds every pending reset notification from the saved timestamps.
    static func sync(_ services: [AIService]) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        let now = Date()
        for service in services {
            for model in service.models {
                for limit in model.limits {
                    guard limit.notify, limit.pausedAt == nil,
                          let resetAt = limit.resetAt, resetAt > now else { continue }
                    let content = UNMutableNotificationContent()
                    content.title = "\(service.name) \(model.name) is available again!"
                    content.body = "Your \(limit.label.lowercased()) usage limit has reset."
                    content.sound = .default
                    let comps = Calendar.current.dateComponents(
                        [.year, .month, .day, .hour, .minute, .second], from: resetAt)
                    let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                    center.add(UNNotificationRequest(
                        identifier: limit.id.uuidString, content: content, trigger: trigger))
                }
            }
        }
    }
}

nonisolated final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
