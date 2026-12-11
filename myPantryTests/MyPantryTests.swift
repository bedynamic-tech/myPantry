import Testing
import Foundation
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
struct BarcodeMatchTests {
    @Test func findsItemByBarcode() throws {
        let container = try ModelContainer(
            for: PantryItem.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        context.insert(PantryItem(name: "Cumin", category: .spices, barcode: "0123456789012"))
        context.insert(PantryItem(name: "Rice", category: .grainsAndRice))

        #expect(PantryItem.matching(barcode: "0123456789012", in: context)?.name == "Cumin")
        #expect(PantryItem.matching(barcode: "999", in: context) == nil)
        #expect(PantryItem.matching(barcode: "  ", in: context) == nil)
    }
}

@MainActor
struct ItemsToBuyTests {
    @Test func usesPerItemThresholdAndOptOut() throws {
        let container = try ModelContainer(
            for: PantryItem.self, GroceryStore.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        context.insert(PantryItem(name: "Rice", quantity: .half, lowThreshold: .half))
        context.insert(PantryItem(name: "Cumin", quantity: .half))
        context.insert(PantryItem(name: "Flour", quantity: .empty))
        context.insert(PantryItem(name: "Saffron", quantity: .empty, remindAtStores: false))

        #expect(PantryItem.itemsToBuy(in: context).map(\.name) == ["Flour", "Rice"])
    }

    @Test func filtersByAssignedStore() throws {
        let container = try ModelContainer(
            for: PantryItem.self, GroceryStore.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let kroger = GroceryStore(name: "Kroger", address: "", coordinate: .init(latitude: 0, longitude: 0))
        let costco = GroceryStore(name: "Costco", address: "", coordinate: .init(latitude: 1, longitude: 1))
        context.insert(kroger)
        context.insert(costco)
        let rice = PantryItem(name: "Rice", quantity: .empty)
        let cumin = PantryItem(name: "Cumin", quantity: .empty)
        context.insert(rice)
        context.insert(cumin)
        rice.stores = [costco]

        #expect(PantryItem.itemsToBuy(at: kroger, in: context).map(\.name) == ["Cumin"])
        #expect(PantryItem.itemsToBuy(at: costco, in: context).map(\.name) == ["Cumin", "Rice"])
    }
}

@MainActor
struct CountTests {
    @Test func sparesKeepItemFromBeingLow() {
        let creamer = PantryItem(name: "Creamer", quantity: .empty)
        creamer.count = 2
        #expect(!creamer.isRunningLow)
        creamer.count = 1
        #expect(creamer.isRunningLow)
    }

    @Test func finishingOneOpensTheNext() {
        let creamer = PantryItem(name: "Creamer", quantity: .quarter)
        creamer.count = 2
        creamer.setLevel(.empty)
        #expect(creamer.count == 1)
        #expect(creamer.quantity == .full)
        creamer.setLevel(.empty)
        #expect(creamer.count == 1)
        #expect(creamer.quantity == .empty)
    }

    @Test func restockUsesUsualAmount() {
        let creamer = PantryItem(name: "Creamer", quantity: .empty)
        creamer.usualBuy = 2
        creamer.restock()
        #expect(creamer.count == 2)
        #expect(creamer.quantity == .full)
        #expect(creamer.reminderName == "Creamer (2)")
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
