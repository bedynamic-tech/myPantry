import Testing
import Foundation
import SwiftData
@testable import PantryApp

struct QuantityLevelTests {
    @Test func lowLevels() {
        #expect(QuantityLevel.quarter.isLow)
        #expect(QuantityLevel.empty.isLow)
        #expect(!QuantityLevel.half.isLow)
        #expect(!QuantityLevel.full.isLow)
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

    @Test func mapsSpiceCategory() {
        #expect(OpenFoodFactsLookup.category(from: ["en:condiments", "en:spices"]) == .spices)
        #expect(OpenFoodFactsLookup.category(from: ["en:unknown"]) == .other)
    }
}
