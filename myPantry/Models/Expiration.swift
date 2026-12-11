import Foundation
import UserNotifications

/// Where an item stands relative to its expiration date.
enum ExpirationStatus: Equatable {
    case none
    case fresh(days: Int)
    case soon(days: Int)
    case expired

    /// Items within this many days count as expiring soon.
    static let soonWindow = 7

    init(expiresAt: Date?, now: Date = .now, calendar: Calendar = .current) {
        guard let expiresAt else { self = .none; return }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: expiresAt)).day ?? 0
        if days < 0 { self = .expired }
        else if days <= Self.soonWindow { self = .soon(days: days) }
        else { self = .fresh(days: days) }
    }

    var needsAttention: Bool {
        switch self {
        case .soon, .expired: true
        default: false
        }
    }

    var label: String? {
        switch self {
        case .none, .fresh: nil
        case .expired: "Expired"
        case .soon(0): "Expires today"
        case .soon(1): "Expires tomorrow"
        case .soon(let days): "Expires in \(days) days"
        }
    }
}

/// Local notifications before an item expires: two days before, at 9 AM.
enum ExpirationReminder {
    static let daysBefore = 2
    static let hour = 9

    static func identifier(for item: PantryItem) -> String {
        "expiry-" + item.objectID.uriRepresentation().absoluteString
    }

    /// When the reminder should fire, or nil if that moment has already passed.
    static func fireDate(for expiresAt: Date, now: Date = .now, calendar: Calendar = .current) -> Date? {
        guard let day = calendar.date(byAdding: .day, value: -daysBefore, to: calendar.startOfDay(for: expiresAt)),
              let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day),
              date > now else { return nil }
        return date
    }

    @MainActor
    static func update(for item: PantryItem) async {
        let center = UNUserNotificationCenter.current()
        // Items saved for the first time get a permanent ID only after saving.
        let id = identifier(for: item)
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let expiresAt = item.expiresAt, let fireDate = fireDate(for: expiresAt) else { return }
        guard await StoreReminder.requestAuthorization() else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(item.name) expires soon"
        content.body = "Best by \(expiresAt.formatted(date: .abbreviated, time: .omitted)). Use it up or add it to your list."
        content.sound = .default
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func cancel(for item: PantryItem) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(for: item)])
    }
}
