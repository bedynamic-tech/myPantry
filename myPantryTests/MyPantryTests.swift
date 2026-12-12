import Testing
import StoreKit
import StoreKitTest
import UIKit
import Foundation
import CoreData
import CoreLocation
import SwiftData
@testable import myPantry

struct QuantityLevelTests {
    @Test func defaultLowLevel() {
        #expect(QuantityLevel.quarter.isLow())
        #expect(QuantityLevel.empty.isLow())
        #expect(!QuantityLevel.half.isLow())
        #expect(!QuantityLevel.full.isLow())
    }

    @Test func customLowLevel() {
        #expect(QuantityLevel.half.isLow(threshold: .half))
        #expect(!QuantityLevel.threeQuarters.isLow(threshold: .half))
        #expect(!QuantityLevel.quarter.isLow(threshold: .empty))
        #expect(QuantityLevel.empty.isLow(threshold: .empty))
    }

    @Test func stepsDown() {
        #expect(QuantityLevel.full.lower == .threeQuarters)
        #expect(QuantityLevel.quarter.lower == .empty)
        #expect(QuantityLevel.empty.lower == .empty)
    }

    @Test func fractionsDescend() {
        let fractions = QuantityLevel.allCases.map(\.fraction)
        #expect(fractions == fractions.sorted(by: >))
    }
}

@MainActor
private func makePantry() -> (PersistenceController, Pantry) {
    let persistence = PersistenceController(inMemory: true)
    let pantry = persistence.makePantry(named: "Test")
    return (persistence, pantry)
}

@MainActor
struct BarcodeMatchTests {
    @Test func findsItemByBarcode() {
        let (persistence, pantry) = makePantry()
        let context = persistence.viewContext
        PantryItem(context: context, name: "Cumin", category: .spices, barcode: "0123456789012", pantry: pantry)
        PantryItem(context: context, name: "Rice", category: .grainsAndRice, pantry: pantry)

        #expect(PantryItem.matching(barcode: "0123456789012", in: pantry)?.name == "Cumin")
        #expect(PantryItem.matching(barcode: "999", in: pantry) == nil)
        #expect(PantryItem.matching(barcode: "  ", in: pantry) == nil)
    }

    @Test func doesNotMatchOtherPantries() {
        let (persistence, pantry) = makePantry()
        let other = persistence.makePantry(named: "Cabin")
        PantryItem(context: persistence.viewContext, name: "Cumin", barcode: "123", pantry: other)
        #expect(PantryItem.matching(barcode: "123", in: pantry) == nil)
    }
}

@MainActor
struct ItemsToBuyTests {
    @Test func usesPerItemThresholdAndOptOut() {
        let (persistence, pantry) = makePantry()
        let context = persistence.viewContext
        PantryItem(context: context, name: "Rice", quantity: .half, lowThreshold: .half, pantry: pantry)
        PantryItem(context: context, name: "Cumin", quantity: .half, pantry: pantry)
        PantryItem(context: context, name: "Flour", quantity: .empty, pantry: pantry)
        PantryItem(context: context, name: "Saffron", quantity: .empty, remindAtStores: false, pantry: pantry)

        #expect(PantryItem.itemsToBuy(in: pantry).map(\.name) == ["Flour", "Rice"])
    }

    @Test func filtersByAssignedStore() {
        let (persistence, pantry) = makePantry()
        let context = persistence.viewContext
        let kroger = GroceryStore(context: context, name: "Kroger", address: "", coordinate: .init(latitude: 0, longitude: 0), pantry: pantry)
        let costco = GroceryStore(context: context, name: "Costco", address: "", coordinate: .init(latitude: 1, longitude: 1), pantry: pantry)
        let rice = PantryItem(context: context, name: "Rice", quantity: .empty, pantry: pantry)
        PantryItem(context: context, name: "Cumin", quantity: .empty, pantry: pantry)
        rice.stores = [costco]

        #expect(PantryItem.itemsToBuy(in: pantry, at: kroger).map(\.name) == ["Cumin"])
        #expect(PantryItem.itemsToBuy(in: pantry, at: costco).map(\.name) == ["Cumin", "Rice"])
    }
}

@MainActor
struct CountTests {
    @Test func sparesKeepItemFromBeingLow() {
        let (persistence, pantry) = makePantry()
        let creamer = PantryItem(context: persistence.viewContext, name: "Creamer", quantity: .empty, pantry: pantry)
        creamer.count = 2
        #expect(!creamer.isRunningLow)
        creamer.count = 1
        #expect(creamer.isRunningLow)
    }

    @Test func finishingOneOpensTheNext() {
        let (persistence, pantry) = makePantry()
        let creamer = PantryItem(context: persistence.viewContext, name: "Creamer", quantity: .quarter, pantry: pantry)
        creamer.count = 2
        creamer.setLevel(.empty)
        #expect(creamer.count == 1)
        #expect(creamer.quantity == .full)
        creamer.setLevel(.empty)
        #expect(creamer.count == 1)
        #expect(creamer.quantity == .empty)
    }

    @Test func restockUsesUsualAmount() {
        let (persistence, pantry) = makePantry()
        let creamer = PantryItem(context: persistence.viewContext, name: "Creamer", quantity: .empty, pantry: pantry)
        creamer.usualBuy = 2
        creamer.restock()
        #expect(creamer.count == 2)
        #expect(creamer.quantity == .full)
        #expect(creamer.reminderName == "Creamer (2)")
    }

    @Test func newItemsGetModelDefaults() {
        let (persistence, _) = makePantry()
        let item = PantryItem(context: persistence.viewContext)
        #expect(item.count == 1)
        #expect(item.quantity == .full)
        #expect(item.lowThreshold == .quarter)
        #expect(item.remindAtStores)
        #expect(item.createdAt != nil)
    }
}

@MainActor
struct PantrySessionTests {
    @Test func createsDefaultPantryAndSwitches() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let session = PantrySession(persistence: PersistenceController(inMemory: true), defaults: defaults)
        #expect(session.pantries.map(\.name) == ["My Pantry"])
        let cabin = session.addPantry(named: "  Cabin ")
        #expect(cabin.name == "Cabin")
        #expect(session.activePantry == cabin)
        session.rename(cabin, to: "Lake House")
        #expect(session.activePantry.name == "Lake House")
        session.delete(cabin)
        #expect(session.activePantry.name == "My Pantry")
    }

    @Test func dropsEmptyPlaceholderWhenSyncedPantryArrives() {
        let persistence = PersistenceController(inMemory: true)
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let session = PantrySession(persistence: persistence, defaults: defaults)
        // The real pantry arrives from iCloud with items in it.
        let synced = persistence.makePantry(named: "My Pantry")
        PantryItem(context: persistence.viewContext, name: "Rice", pantry: synced)
        persistence.save()
        session.refresh()
        #expect(session.pantries.count == 1)
        #expect(session.activePantry == synced)
    }

    @Test func keepsAnotherDevicesEmptyPantry() {
        // Another device's empty "My Pantry" syncs in. This device must not delete it, or the two
        // devices keep deleting and recreating each other's placeholder.
        let persistence = PersistenceController(inMemory: true)
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let session = PantrySession(persistence: persistence, defaults: defaults)
        PantryItem(context: persistence.viewContext, name: "Rice", pantry: session.activePantry)
        persistence.save()
        session.refresh()   // Ours is in use now, so it's no longer a placeholder.
        let fromOtherDevice = persistence.makePantry(named: "My Pantry")
        session.refresh()
        #expect(session.pantries.count == 2)
        #expect(session.pantries.contains(fromOtherDevice))
    }

    @Test func orphanedItemsJoinDefaultPantry() {
        let persistence = PersistenceController(inMemory: true)
        PantryItem(context: persistence.viewContext, name: "Loose")
        let pantry = persistence.ensureDefaultPantry()
        #expect(pantry.items.map(\.name) == ["Loose"])
    }
}

@MainActor
struct LegacyImportTests {
    @Test func copiesItemsStoresAndLinks() throws {
        let url = URL.temporaryDirectory.appending(path: "legacy-\(UUID().uuidString).store")
        do {
            let legacy = try ModelContainer(
                for: Schema(versionedSchema: LegacySchemaV1.self),
                configurations: ModelConfiguration(url: url, cloudKitDatabase: .none)
            )
            let context = legacy.mainContext
            let store = LegacySchemaV1.GroceryStore(name: "Kroger", latitude: 1, longitude: 2)
            let item = LegacySchemaV1.PantryItem(name: "Cumin", categoryRaw: "spices", quantityRaw: "half")
            item.count = 3
            context.insert(store)
            context.insert(item)
            item.stores = [store]
            try context.save()
        }

        let (persistence, pantry) = makePantry()
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        LegacyImporter.importIfNeeded(into: persistence, pantry: pantry, from: url, defaults: defaults)

        let item = try #require(pantry.items.first)
        #expect(item.name == "Cumin")
        #expect(item.category == .spices)
        #expect(item.quantity == .half)
        #expect(item.count == 3)
        #expect(item.stores.map(\.name) == ["Kroger"])
        #expect(pantry.stores.first?.latitude == 1)
        #expect(defaults.bool(forKey: LegacyImporter.doneKey))

        // Running again does not duplicate.
        LegacyImporter.importIfNeeded(into: persistence, pantry: pantry, from: url, defaults: defaults)
        #expect(pantry.items.count == 1)
    }
}

struct ExpirationTests {
    let calendar = Calendar(identifier: .gregorian)

    @Test func status() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(ExpirationStatus(expiresAt: nil, now: now) == .none)
        #expect(ExpirationStatus(expiresAt: now.addingTimeInterval(-86_400 * 2), now: now, calendar: calendar) == .expired)
        #expect(ExpirationStatus(expiresAt: now.addingTimeInterval(86_400 * 3), now: now, calendar: calendar) == .soon(days: 3))
        #expect(ExpirationStatus(expiresAt: now.addingTimeInterval(86_400 * 30), now: now, calendar: calendar) == .fresh(days: 30))
    }

    @Test func reminderTwoDaysBeforeAtNine() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let expires = now.addingTimeInterval(86_400 * 10)
        let fire = try #require(ExpirationReminder.fireDate(for: expires, daysBefore: 2, now: now, calendar: calendar))
        #expect(calendar.component(.hour, from: fire) == 9)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: fire), to: calendar.startOfDay(for: expires)).day
        #expect(days == 2)
        #expect(ExpirationReminder.fireDate(for: now, daysBefore: 2, now: now, calendar: calendar) == nil)
    }

    @Test func categoriesSortAlphabeticallyWithOtherLast() {
        let labels = ItemCategory.sorted.map(\.label)
        #expect(labels.last == "Other")
        #expect(Array(labels.dropLast()) == labels.dropLast().sorted())
    }

    @Test func perishableCategoriesSuggestDates() {
        #expect(ItemCategory.dairy.suggestsExpiration)
        #expect(!ItemCategory.spices.suggestsExpiration)
        #expect(!ItemCategory.pastaAndNoodles.suggestsExpiration)
    }
}

struct CategoryMappingTests {
    @Test func oranges() {
        #expect(OpenFoodFactsLookup.category(from: ["Navel Oranges", "en:plant-based-foods-and-beverages", "en:plant-based-foods", "en:fruits-and-vegetables-based-foods", "en:fruits-based-foods", "en:fruits", "en:citrus", "en:oranges"]) == .produce)
        #expect(OpenFoodFactsLookup.category(from: ["Oranges"]) == .produce)
    }

    @Test func specificBeatsGeneral() {
        #expect(OpenFoodFactsLookup.category(from: ["Orange Juice", "en:plant-based-foods-and-beverages", "en:beverages", "en:fruit-juices", "en:orange-juices"]) == .beverages)
        #expect(OpenFoodFactsLookup.category(from: ["Diced Tomatoes", "en:plant-based-foods", "en:canned-foods", "en:canned-tomatoes"]) == .cannedGoods)
    }
}

@MainActor
struct SharingPurchaseTests {
    @Test func subscriptionUnlocksSharing() async throws {
        let session = try SKTestSession(configurationFileNamed: "Products")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true

        let products = try await Product.products(for: PremiumAccess.sharingProductIDs)
        let monthly = try #require(products.first { $0.id == PremiumAccess.monthlyProductID })
        let yearly = try #require(products.first { $0.id == PremiumAccess.yearlyProductID })
        #expect(monthly.type == .autoRenewable && yearly.type == .autoRenewable)
        #expect(monthly.subscription?.subscriptionPeriod.unit == .month)
        #expect(yearly.subscription?.subscriptionPeriod.unit == .year)
        #expect(monthly.price == Decimal(string: "1.99"))
        #expect(yearly.price == Decimal(string: "9.99"))
        #expect(monthly.subscription?.subscriptionGroupID == yearly.subscription?.subscriptionGroupID)
        let product = yearly

        let premium = PremiumAccess()
        await premium.refresh()
        #expect(!premium.hasSharingPurchase)
        _ = try await product.purchase()
        await premium.refresh()
        #expect(premium.hasSharingPurchase)
        #expect(premium.activePlanID == PremiumAccess.yearlyProductID)
        #expect(premium.renewalDate != nil)
        #expect(premium.willAutoRenew)
    }
}

@MainActor
struct SettingsSyncTests {
    @Test func syncsSettingsBothWays() {
        let cloud = NSUbiquitousKeyValueStore()
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let context = PersistenceController(inMemory: true).viewContext
        for key in SettingsSync.syncedKeys { cloud.removeObject(forKey: key) }

        // A setting already in iCloud is applied on a new device.
        cloud.set("fraction", forKey: QuantityDisplay.storageKey)
        let sync = SettingsSync(context: context, cloud: cloud, defaults: defaults)
        #expect(defaults.string(forKey: QuantityDisplay.storageKey) == "fraction")

        // Changing a setting here sends it to iCloud.
        defaults.set(5, forKey: ExpirationReminder.daysBeforeKey)
        #expect(cloud.object(forKey: ExpirationReminder.daysBeforeKey) as? Int == 5)

        // A change from another device is applied here.
        cloud.set("level", forKey: QuantityDisplay.storageKey)
        NotificationCenter.default.post(name: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud,
                                        userInfo: [NSUbiquitousKeyValueStoreChangedKeysKey: [QuantityDisplay.storageKey]])
        #expect(defaults.string(forKey: QuantityDisplay.storageKey) == "level")
        _ = sync
    }
}

@MainActor
struct PhotoSizeTests {
    @Test func photosAreStoredSmall() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        // A busy 3x photo, like a camera shot.
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 750), format: format).image { ctx in
            for i in 0..<400 {
                UIColor(hue: CGFloat(i % 37) / 37, saturation: 0.8, brightness: 0.9, alpha: 1).setFill()
                ctx.fill(CGRect(x: (i * 53) % 1000, y: (i * 31) % 750, width: 90, height: 70))
            }
        }
        let data = try #require(photo.pantryPhotoData())
        let decoded = try #require(UIImage(data: data))
        #expect(max(decoded.size.width * decoded.scale, decoded.size.height * decoded.scale) <= 1024)
        #expect(data.count < 250_000)
    }

    @Test func shrinksExistingLargePhotos() throws {
        let persistence = PersistenceController(inMemory: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 3000), format: format).image { ctx in
            for i in 0..<2000 {
                UIColor(white: CGFloat(i % 97) / 97, alpha: 1).setFill()
                ctx.fill(CGRect(x: (i * 71) % 3000, y: (i * 43) % 3000, width: 40, height: 40))
            }
        }
        let original = try #require(big.pngData())
        let item = PantryItem(context: persistence.viewContext, name: "Rice", photoData: original)
        persistence.save()
        persistence.shrinkLargePhotos()
        let stored = try #require(item.photoData)
        #expect(PersistenceController.isHEIC(stored))
        #expect(stored.count < original.count)
        let decoded = try #require(UIImage(data: stored))
        #expect(max(decoded.size.width, decoded.size.height) * decoded.scale <= 1024)
    }
}

@MainActor
struct StoreMonitorLaunchTests {
    /// Launch and an incoming iCloud change both start monitoring at once. Creating two CLMonitors
    /// with the same name crashed the app on its first launch.
    @Test func concurrentStartAndSyncDoNotCrash() async {
        let persistence = PersistenceController(inMemory: true)
        let pantry = persistence.ensureDefaultPantry()
        let store = GroceryStore(context: persistence.viewContext, name: "Market", address: "1 Main St",
                                 coordinate: CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3), pantry: pantry)
        store.remindersEnabled = true
        persistence.save()
        let monitor = StoreMonitor(persistence: persistence)
        async let a: Void = monitor.start()
        async let b: Void = monitor.sync()
        async let c: Void = monitor.sync()
        _ = await (a, b, c)
    }
}

@MainActor
struct AppIconTests {
    @Test func loadsIconForShareSheets() throws {
        let icon = try #require(UIImage.appIcon)
        #expect(icon.size.width >= 60)
    }
}

struct StoreReminderTests {
    @Test func noReminderWhenNothingIsLow() {
        #expect(StoreReminder.content(storeName: "Kroger", itemNames: []) == nil)
    }

    @Test func listsItems() throws {
        let text = try #require(StoreReminder.content(storeName: "Kroger", itemNames: ["Cumin", "Rice"]))
        #expect(text.title == "At Kroger")
        #expect(text.body == "You're low on Cumin and Rice.")
    }

    @Test func truncatesLongLists() throws {
        let text = try #require(StoreReminder.content(storeName: "Costco", itemNames: ["A", "B", "C", "D", "E", "F"]))
        #expect(text.body == "You're low on A, B, C, D, and 2 more.")
    }
}

struct OpenFoodFactsParsingTests {
    @Test func parsesFoundProduct() throws {
        let json = """
        {"status":1,"product":{"product_name":"Spaghetti n.5","brands":"Barilla, Barilla Group",
        "quantity":"500 g","image_front_url":"https://images.example/front.jpg",
        "categories_tags":["en:plant-based-foods","en:pastas","en:spaghetti"]}}
        """
        let info = try #require(try OpenFoodFactsLookup.parse(Data(json.utf8), barcode: "8076800195057"))
        #expect(info.displayName == "Barilla Spaghetti n.5")
        #expect(info.size == "500 g")
        #expect(info.suggestedCategory == .pastaAndNoodles)
        #expect(info.imageURL?.absoluteString == "https://images.example/front.jpg")
    }

    @Test func returnsNilWhenNotFound() throws {
        let json = #"{"status":0,"status_verbose":"product not found"}"#
        #expect(try OpenFoodFactsLookup.parse(Data(json.utf8), barcode: "1") == nil)
    }

    @Test func parsesSearchResults() throws {
        let json = """
        {"hits":[{"code":"0089836185143","brands":["xx:simply-organic"],"quantity":"2.31 oz (65g)",
        "product_name":"Cumin","image_front_url":"https://images.example/cumin.jpg"},
        {"code":"0089836185143","product_name":"Cumin duplicate"},
        {"code":"1","product_name":""}]}
        """
        let results = try OpenFoodFactsLookup.parseSearch(Data(json.utf8))
        #expect(results.count == 1)
        #expect(results[0].displayName == "Simply Organic Cumin")
        #expect(results[0].suggestedCategory == .spices)
    }

    @Test func mapsSpiceCategory() {
        #expect(OpenFoodFactsLookup.category(from: ["en:condiments", "en:spices"]) == .spices)
        #expect(OpenFoodFactsLookup.category(from: ["en:unknown"]) == .other)
    }
}
