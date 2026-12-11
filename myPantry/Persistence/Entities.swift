import Foundation
import CoreData
import CoreLocation

// Core Data entities. The model itself is built in code in `PantryModel`.
// CloudKit needs every attribute to be optional or have a default, and every relationship
// to be optional with an inverse, which the model follows.

/// A pantry: the unit that gets shared. Items and stores belong to one pantry.
@objc(Pantry)
final class Pantry: NSManagedObject {
    @NSManaged var name: String
    @NSManaged var createdAt: Date?
    @NSManaged var items: Set<PantryItem>
    @NSManaged var stores: Set<GroceryStore>

    override func awakeFromInsert() {
        super.awakeFromInsert()
        createdAt = .now
    }

    var sortedStores: [GroceryStore] {
        stores.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// A single thing on the pantry shelf, such as a jar of cumin or a box of spaghetti.
@objc(PantryItem)
final class PantryItem: NSManagedObject {
    @NSManaged var name: String
    @NSManaged var categoryRaw: String
    @NSManaged var quantityRaw: String
    @NSManaged var barcode: String?
    @NSManaged var notes: String
    /// The item counts as running low at or below this level. Defaults to 1/4.
    @NSManaged var lowThresholdRaw: String
    /// How many you have, counting the open one. Spares keep an item from being low.
    @NSManaged var count: Int64
    /// How many you normally buy at once, shown in store reminders.
    @NSManaged var usualBuy: Int64
    /// Include this item in arrival reminders at saved stores when it is low.
    @NSManaged var remindAtStores: Bool
    /// JPEG data for the item's photo, stored outside the database file.
    @NSManaged var photoData: Data?
    /// Optional "best by" date.
    @NSManaged var expiresAt: Date?
    /// Nutrition facts as JSON (see `NutritionFacts`).
    @NSManaged var nutritionJSON: String?
    @NSManaged var createdAt: Date?
    @NSManaged var updatedAt: Date?
    @NSManaged var pantry: Pantry?
    /// Stores this item should be bought at. Empty means any saved store.
    @NSManaged var stores: Set<GroceryStore>

    override func awakeFromInsert() {
        super.awakeFromInsert()
        createdAt = .now
        updatedAt = .now
    }

    @discardableResult
    convenience init(
        context: NSManagedObjectContext,
        name: String,
        category: ItemCategory = .other,
        quantity: QuantityLevel = .full,
        barcode: String? = nil,
        notes: String = "",
        photoData: Data? = nil,
        lowThreshold: QuantityLevel = .quarter,
        remindAtStores: Bool = true,
        pantry: Pantry? = nil
    ) {
        self.init(context: context)
        self.name = name
        self.category = category
        self.quantityRaw = quantity.rawValue
        self.barcode = barcode
        self.notes = notes
        self.photoData = photoData
        self.lowThreshold = lowThreshold
        self.remindAtStores = remindAtStores
        self.pantry = pantry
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

    /// True when the item is at or below its low level with no spares, so it is worth buying.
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

    /// True when this item has no specific stores, or includes `store`.
    func isBought(at store: GroceryStore) -> Bool {
        stores.isEmpty || stores.contains(store)
    }

    var expiration: ExpirationStatus { ExpirationStatus(expiresAt: expiresAt) }

    var nutrition: NutritionFacts? {
        get {
            guard let data = nutritionJSON?.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode(NutritionFacts.self, from: data)
        }
        set {
            guard let newValue, !newValue.isEmpty, let data = try? JSONEncoder().encode(newValue) else {
                nutritionJSON = nil
                return
            }
            nutritionJSON = String(decoding: data, as: UTF8.self)
        }
    }
}

extension PantryItem {
    /// Items in `pantry` that are low and opted in to store reminders, sorted by name.
    /// With a store, only items assigned to it (or to any store) are included.
    static func itemsToBuy(in pantry: Pantry, at store: GroceryStore? = nil) -> [PantryItem] {
        pantry.items
            .filter { $0.remindAtStores && $0.isRunningLow && (store == nil || $0.isBought(at: store!)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Finds the item in `pantry` with a matching barcode, if one has been saved.
    static func matching(barcode: String, in pantry: Pantry) -> PantryItem? {
        let code = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return nil }
        return pantry.items.first { $0.barcode == code }
    }
}

/// A place the user shops. Arriving here triggers a reminder about low items.
@objc(GroceryStore)
final class GroceryStore: NSManagedObject {
    @NSManaged var name: String
    @NSManaged var address: String
    @NSManaged var latitude: Double
    @NSManaged var longitude: Double
    /// Geofence radius in meters.
    @NSManaged var radius: Double
    @NSManaged var remindersEnabled: Bool
    /// Last time an arrival reminder fired here, used to avoid repeat alerts.
    @NSManaged var lastRemindedAt: Date?
    /// Stable identifier used for location monitoring.
    @NSManaged var monitorID: String
    @NSManaged var pantry: Pantry?
    /// Items assigned to this store specifically.
    @NSManaged var items: Set<PantryItem>

    @discardableResult
    convenience init(context: NSManagedObjectContext, name: String, address: String,
                     coordinate: CLLocationCoordinate2D, pantry: Pantry?) {
        self.init(context: context)
        self.name = name
        self.address = address
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
        self.monitorID = UUID().uuidString
        self.pantry = pantry
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

extension Pantry: Identifiable {}
extension PantryItem: Identifiable {}
extension GroceryStore: Identifiable {}
