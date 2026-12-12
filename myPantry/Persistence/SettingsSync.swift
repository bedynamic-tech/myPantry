import Foundation
import CoreData

/// Keeps the user's settings the same on all their devices through iCloud key-value storage.
/// Settings are read and written through UserDefaults (and @AppStorage) as usual; this mirrors
/// the listed keys to iCloud and applies changes that arrive from other devices.
@MainActor
final class SettingsSync {
    static let syncedKeys = [QuantityDisplay.storageKey, ExpirationReminder.daysBeforeKey]

    private let cloud: NSUbiquitousKeyValueStore
    private let defaults: UserDefaults
    private let context: NSManagedObjectContext
    private var applyingCloudChange = false
    private var observers: [NSObjectProtocol] = []

    init(context: NSManagedObjectContext,
         cloud: NSUbiquitousKeyValueStore = .default,
         defaults: UserDefaults = .standard) {
        self.context = context
        self.cloud = cloud
        self.defaults = defaults

        observers.append(NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud, queue: .main
        ) { [weak self] note in
            let keys = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String]
            MainActor.assumeIsolated { self?.applyFromCloud(keys: keys) }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: defaults, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.pushToCloud() }
        })

        cloud.synchronize()
        // On a new device, take what's in iCloud; otherwise share this device's settings.
        if Self.syncedKeys.contains(where: { cloud.object(forKey: $0) != nil }) {
            applyFromCloud(keys: nil)
        } else {
            pushToCloud()
        }
    }

    private func applyFromCloud(keys: [String]?) {
        applyingCloudChange = true
        defer { applyingCloudChange = false }
        var remindersChanged = false
        for key in keys ?? Self.syncedKeys where Self.syncedKeys.contains(key) {
            guard let value = cloud.object(forKey: key) else { continue }
            if (defaults.object(forKey: key) as? NSObject) != (value as? NSObject) {
                defaults.set(value, forKey: key)
                if key == ExpirationReminder.daysBeforeKey { remindersChanged = true }
            }
        }
        if remindersChanged {
            let context = context
            Task { await ExpirationReminder.rescheduleAll(in: context) }
        }
    }

    private func pushToCloud() {
        guard !applyingCloudChange else { return }
        for key in Self.syncedKeys {
            guard let value = defaults.object(forKey: key) else { continue }
            if (cloud.object(forKey: key) as? NSObject) != (value as? NSObject) {
                cloud.set(value, forKey: key)
            }
        }
    }
}
