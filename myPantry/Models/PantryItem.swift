import Foundation
import SwiftData

/// A single thing on the pantry shelf, such as a jar of cumin or a box of spaghetti.
@Model
final class PantryItem {
    var name: String
    var categoryRaw: String
    var quantityRaw: String
    var barcode: String?
    var notes: String

    /// The item counts as running low at or below this level. Defaults to 1/4.
    var lowThresholdRaw: String = QuantityLevel.quarter.rawValue

    /// How many you have, counting the open one. Spares keep an item from being low.
    var count: Int = 1

    /// How many you normally buy at once, shown in store reminders.
    var usualBuy: Int = 1

    /// Include this item in arrival reminders at saved stores when it is low.
    var remindAtStores: Bool = true

    /// Stores this item should be bought at. Empty means any saved store.
    @Relationship(inverse: \GroceryStore.items)
    var stores: [GroceryStore] = []

    /// JPEG data for the item's photo. Stored outside the database file to keep it small.
    @Attribute(.externalStorage)
    var photoData: Data?

    var createdAt: Date
    var updatedAt: Date

    init(
        name: String,
        category: ItemCategory = .other,
        quantity: QuantityLevel = .full,
        barcode: String? = nil,
        notes: String = "",
        photoData: Data? = nil,
        lowThreshold: QuantityLevel = .quarter,
        remindAtStores: Bool = true
    ) {
        self.name = name
        self.categoryRaw = category.rawValue
        self.quantityRaw = quantity.rawValue
        self.barcode = barcode
        self.notes = notes
        self.photoData = photoData
        self.lowThresholdRaw = lowThreshold.rawValue
        self.remindAtStores = remindAtStores
        self.createdAt = .now
        self.updatedAt = .now
    }

    var category: ItemCategory {
        get { ItemCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    var quantity: QuantityLevel {
        get { QuantityLevel(rawValue: quantityRaw) ?? .full }
        set {
            quantityRaw = newValue.rawValue
            updatedAt = .now
        }
    }

    var lowThreshold: QuantityLevel {
        get { QuantityLevel(rawValue: lowThresholdRaw) ?? .quarter }
        set { lowThresholdRaw = newValue.rawValue }
    }

    /// True when the item is at or below its low level, so it is worth buying.
    var isRunningLow: Bool { count <= 1 && quantity.isLow(threshold: lowThreshold) }

    /// Name for store reminders, with the usual amount when it is more than one.
    var reminderName: String { usualBuy > 1 ? "\(name) (\(usualBuy))" : name }

    /// Sets the level of the open one. Finishing it with spares left opens the next one.
    func setLevel(_ level: QuantityLevel) {
        if level == .empty && count > 1 {
            count -= 1
            quantity = .full
        } else {
            quantity = level
        }
    }

    /// Back to full stock after shopping.
    func restock() {
        count = max(usualBuy, 1)
        quantity = .full
    }
}

extension PantryItem {
    /// Items that are low and opted in to store reminders, sorted by name.
    /// With a store, only items assigned to it (or to any store) are included.
    static func itemsToBuy(at store: GroceryStore? = nil, in context: ModelContext) -> [PantryItem] {
        let descriptor = FetchDescriptor<PantryItem>(
            predicate: #Predicate { $0.remindAtStores },
            sortBy: [SortDescriptor(\.name)]
        )
        return ((try? context.fetch(descriptor)) ?? []).filter { item in
            item.isRunningLow && (store == nil || item.isBought(at: store!))
        }
    }

    /// True when this item has no specific stores, or includes `store`.
    func isBought(at store: GroceryStore) -> Bool {
        stores.isEmpty || stores.contains { $0.persistentModelID == store.persistentModelID }
    }

    /// Finds the item with a matching barcode, if one has been saved.
    static func matching(barcode: String, in context: ModelContext) -> PantryItem? {
        let code = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return nil }
        var descriptor = FetchDescriptor<PantryItem>(predicate: #Predicate { $0.barcode == code })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}
