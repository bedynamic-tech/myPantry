import Foundation
import CoreData
import UserNotifications

/// Where an item stands relative to its expiration date.
enum ExpirationStatus: Equatable {
    case none
    case fresh(days: Int)
    case soon(days: Int)
    case expired

    /// Items within this many days count as expiring soon: a week, or longer if the reminder is set earlier.
    static var soonWindow: Int { max(7, ExpirationReminder.daysBefore) }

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
        case .expired: String(localized: "Expired")
        case .soon(0): String(localized: "Expires today")
        case .soon(1): String(localized: "Expires tomorrow")
        case .soon(let days): String(localized: "Expires in \(days) days")
        }
    }
}

/// Local notifications before an item expires, at 9 AM. How many days ahead is a setting.
enum ExpirationReminder {
    static let daysBeforeKey = "expirationReminderDays"
    static let defaultDaysBefore = 2
    static let dayChoices = [0, 1, 2, 3, 5, 7, 14]

    static var daysBefore: Int {
        UserDefaults.standard.object(forKey: daysBeforeKey) as? Int ?? defaultDaysBefore
    }

    static func describe(_ days: Int) -> String {
        switch days {
        case 0: String(localized: "On the day")
        case 1: String(localized: "1 day before")
        case 7: String(localized: "1 week before")
        case 14: String(localized: "2 weeks before")
        default: String(localized: "\(days) days before")
        }
    }
    static let hour = 9

    static func identifier(for item: PantryItem) -> String {
        "expiry-" + item.objectID.uriRepresentation().absoluteString
    }

    /// When the reminder should fire, or nil if that moment has already passed.
    static func fireDate(for expiresAt: Date, daysBefore: Int = daysBefore, now: Date = .now, calendar: Calendar = .current) -> Date? {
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
        content.title = String(localized: "\(item.name) expires soon")
        content.body = String(localized: "Best by \(expiresAt.formatted(date: .abbreviated, time: .omitted)). Use it up or add it to your list.")
        content.sound = .default
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// Reschedules every dated item, after the reminder setting changes.
    @MainActor
    static func rescheduleAll(in context: NSManagedObjectContext) async {
        let request = NSFetchRequest<PantryItem>(entityName: "PantryItem")
        request.predicate = NSPredicate(format: "expiresAt != nil")
        for item in (try? context.fetch(request)) ?? [] {
            await update(for: item)
        }
    }

    static func cancel(for item: PantryItem) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(for: item)])
    }
}
