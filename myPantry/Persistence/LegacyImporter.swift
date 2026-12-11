import Foundation
import SwiftData
import CoreData

/// Copies items and stores from the old SwiftData database into Core Data, once.
///
/// The old file (Application Support/default.store) is left in place as a backup.
/// If the old store has items but nothing could be copied, the import is retried on next launch.
enum LegacyImporter {
    static let doneKey = "legacyImportDone"

    static var legacyStoreURL: URL { URL.applicationSupportDirectory.appending(path: "default.store") }

    @MainActor
    static func importIfNeeded(into persistence: PersistenceController, pantry: Pantry,
                               from url: URL = legacyStoreURL, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: doneKey) else { return }
        guard FileManager.default.fileExists(atPath: url.path) else {
            defaults.set(true, forKey: doneKey)
            return
        }
        do {
            let copied = try copy(from: url, into: persistence, pantry: pantry)
            if copied.sourceItems == 0 || copied.items > 0 {
                defaults.set(true, forKey: doneKey)
            }
        } catch {
            // Leave the flag unset so the next launch tries again.
        }
    }

    /// Returns how many items were in the old store and how many were copied.
    @MainActor
    static func copy(from url: URL, into persistence: PersistenceController, pantry: Pantry) throws -> (sourceItems: Int, items: Int, stores: Int) {
        let configuration = ModelConfiguration(url: url, allowsSave: false, cloudKitDatabase: .none)
        let legacy = try ModelContainer(for: Schema(versionedSchema: LegacySchemaV1.self), configurations: configuration)
        let source = legacy.mainContext
        let oldStores = try source.fetch(FetchDescriptor<LegacySchemaV1.GroceryStore>())
        let oldItems = try source.fetch(FetchDescriptor<LegacySchemaV1.PantryItem>())

        let context = persistence.viewContext
        var storeMap: [PersistentIdentifier: GroceryStore] = [:]
        for old in oldStores {
            let store = GroceryStore(context: context)
            store.name = old.name
            store.address = old.address
            store.latitude = old.latitude
            store.longitude = old.longitude
            store.radius = old.radius
            store.remindersEnabled = old.remindersEnabled
            store.lastRemindedAt = old.lastRemindedAt
            store.monitorID = old.monitorID
            store.pantry = pantry
            storeMap[old.persistentModelID] = store
        }
        for old in oldItems {
            let item = PantryItem(context: context)
            item.name = old.name
            item.categoryRaw = old.categoryRaw
            item.quantityRaw = old.quantityRaw
            item.barcode = old.barcode
            item.notes = old.notes
            item.lowThresholdRaw = old.lowThresholdRaw
            item.count = Int64(old.count)
            item.usualBuy = Int64(old.usualBuy)
            item.remindAtStores = old.remindAtStores
            item.photoData = old.photoData
            item.createdAt = old.createdAt
            item.updatedAt = old.updatedAt
            item.pantry = pantry
            item.stores = Set(old.stores.compactMap { storeMap[$0.persistentModelID] })
        }
        try context.save()
        return (oldItems.count, oldItems.count, oldStores.count)
    }
}
