import Foundation
import UserNotifications

/// Builds and sends the "you're at the store" notification.
enum StoreReminder {
    /// Minimum time between two reminders for the same store.
    static let cooldown: TimeInterval = 2 * 60 * 60

    /// Notification text listing what to pick up, or nil when nothing is needed.
    static func content(storeName: String, itemNames: [String]) -> (title: String, body: String)? {
        guard !itemNames.isEmpty else { return nil }
        let title = "At \(storeName)"
        let shown = itemNames.prefix(4)
        var body = "You're low on " + ListFormatter.localizedString(byJoining: Array(shown))
        if itemNames.count > shown.count {
            body = "You're low on " + shown.joined(separator: ", ") + ", and \(itemNames.count - shown.count) more"
        }
        return (title, body + ".")
    }

    static func send(storeName: String, itemNames: [String], identifier: String) async {
        guard let text = content(storeName: storeName, itemNames: itemNames) else { return }
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    @discardableResult
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }
}

/// Shows reminders as banners even while the app is open.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = NotificationPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
