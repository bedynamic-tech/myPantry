import Foundation
import SwiftData

/// The SwiftData models used before iCloud sharing (versions 0.1 to 0.2).
///
/// Kept only so `LegacyImporter` can read the old on-device store and copy it into Core Data.
/// The nested type names match the original classes, so SwiftData finds the same entities.
enum LegacySchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [PantryItem.self, GroceryStore.self] }

    @Model
    final class PantryItem {
        var name: String
        var categoryRaw: String
        var quantityRaw: String
        var barcode: String?
        var notes: String
        var lowThresholdRaw: String = "quarter"
        var count: Int = 1
        var usualBuy: Int = 1
        var remindAtStores: Bool = true
        @Relationship(inverse: \LegacySchemaV1.GroceryStore.items)
        var stores: [GroceryStore] = []
        @Attribute(.externalStorage)
        var photoData: Data?
        var createdAt: Date
        var updatedAt: Date

        init(name: String, categoryRaw: String = "other", quantityRaw: String = "full") {
            self.name = name
            self.categoryRaw = categoryRaw
            self.quantityRaw = quantityRaw
            self.notes = ""
            self.createdAt = .now
            self.updatedAt = .now
        }
    }

    @Model
    final class GroceryStore {
        var name: String
        var address: String
        var latitude: Double
        var longitude: Double
        var radius: Double
        var remindersEnabled: Bool
        var lastRemindedAt: Date?
        var monitorID: String
        var items: [PantryItem] = []

        init(name: String, latitude: Double = 0, longitude: Double = 0) {
            self.name = name
            self.address = ""
            self.latitude = latitude
            self.longitude = longitude
            self.radius = 150
            self.remindersEnabled = true
            self.monitorID = UUID().uuidString
        }
    }
}
