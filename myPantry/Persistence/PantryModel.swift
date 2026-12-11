import CoreData

/// The Core Data model, built in code so it is easy to review alongside the entity classes.
enum PantryModel {
    /// One shared instance. Core Data expects a single model object per process.
    nonisolated(unsafe) static let shared: NSManagedObjectModel = make()

    private static func make() -> NSManagedObjectModel {
        let pantry = NSEntityDescription()
        pantry.name = "Pantry"
        pantry.managedObjectClassName = "Pantry"

        let item = NSEntityDescription()
        item.name = "PantryItem"
        item.managedObjectClassName = "PantryItem"

        let store = NSEntityDescription()
        store.name = "GroceryStore"
        store.managedObjectClassName = "GroceryStore"

        pantry.properties = [
            attribute("name", .string, default: "My Pantry"),
            attribute("createdAt", .date),
        ]

        let photo = attribute("photoData", .binaryData)
        photo.allowsExternalBinaryDataStorage = true
        item.properties = [
            attribute("name", .string, default: ""),
            attribute("categoryRaw", .string, default: ItemCategory.other.rawValue),
            attribute("quantityRaw", .string, default: QuantityLevel.full.rawValue),
            attribute("barcode", .string),
            attribute("notes", .string, default: ""),
            attribute("lowThresholdRaw", .string, default: QuantityLevel.quarter.rawValue),
            attribute("count", .integer64, default: 1),
            attribute("usualBuy", .integer64, default: 1),
            attribute("remindAtStores", .boolean, default: true),
            photo,
            attribute("expiresAt", .date),
            attribute("nutritionJSON", .string),
            attribute("createdAt", .date),
            attribute("updatedAt", .date),
        ]

        store.properties = [
            attribute("name", .string, default: ""),
            attribute("address", .string, default: ""),
            attribute("latitude", .double, default: 0.0),
            attribute("longitude", .double, default: 0.0),
            attribute("radius", .double, default: 150.0),
            attribute("remindersEnabled", .boolean, default: true),
            attribute("lastRemindedAt", .date),
            attribute("monitorID", .string, default: ""),
        ]

        // Pantry <->> items, Pantry <->> stores. Deleting a pantry deletes its contents.
        relate(pantry, "items", toMany: item, "pantry", ownerDeletes: true)
        relate(pantry, "stores", toMany: store, "pantry", ownerDeletes: true)

        // Items <<->> stores
        let itemStores = NSRelationshipDescription()
        itemStores.name = "stores"
        itemStores.destinationEntity = store
        itemStores.minCount = 0
        itemStores.maxCount = 0
        itemStores.isOptional = true
        itemStores.deleteRule = .nullifyDeleteRule
        let storeItems = NSRelationshipDescription()
        storeItems.name = "items"
        storeItems.destinationEntity = item
        storeItems.minCount = 0
        storeItems.maxCount = 0
        storeItems.isOptional = true
        storeItems.deleteRule = .nullifyDeleteRule
        itemStores.inverseRelationship = storeItems
        storeItems.inverseRelationship = itemStores
        item.properties.append(itemStores)
        store.properties.append(storeItems)

        let model = NSManagedObjectModel()
        model.entities = [pantry, item, store]
        return model
    }

    private static func attribute(_ name: String, _ type: NSAttributeDescription.AttributeType, default value: Any? = nil) -> NSAttributeDescription {
        let attribute = NSAttributeDescription()
        attribute.name = name
        attribute.type = type
        attribute.isOptional = true
        attribute.defaultValue = value
        return attribute
    }

    private static func relate(_ owner: NSEntityDescription, _ manyName: String, toMany child: NSEntityDescription, _ oneName: String, ownerDeletes: Bool) {
        let many = NSRelationshipDescription()
        many.name = manyName
        many.destinationEntity = child
        many.minCount = 0
        many.maxCount = 0
        many.isOptional = true
        many.deleteRule = ownerDeletes ? .cascadeDeleteRule : .nullifyDeleteRule

        let one = NSRelationshipDescription()
        one.name = oneName
        one.destinationEntity = owner
        one.minCount = 0
        one.maxCount = 1
        one.isOptional = true
        one.deleteRule = .nullifyDeleteRule

        many.inverseRelationship = one
        one.inverseRelationship = many
        owner.properties.append(many)
        child.properties.append(one)
    }
}
