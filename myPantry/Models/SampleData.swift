#if DEBUG
import SwiftData

/// Example items for the simulator. Launch with the argument -seedSampleData.
@MainActor
enum SampleData {
    static func insert(into context: ModelContext) {
        guard ((try? context.fetchCount(FetchDescriptor<PantryItem>())) ?? 0) == 0 else { return }
        let creamer = PantryItem(name: "Coffee Mate Original Liquid Coffee Creamer", category: .beverages, quantity: .half)
        creamer.count = 2
        creamer.usualBuy = 2
        let items = [
            PantryItem(name: "Ground Cumin", category: .spices, quantity: .quarter),
            PantryItem(name: "McCormick Smoked Paprika", category: .spices, quantity: .threeQuarters),
            PantryItem(name: "Barilla Spaghetti No. 5", category: .pastaAndNoodles, quantity: .full),
            PantryItem(name: "Jasmine Rice", category: .grainsAndRice, quantity: .half, lowThreshold: .half),
            PantryItem(name: "King Arthur Unbleached All-Purpose Flour", category: .baking, quantity: .empty),
            creamer,
        ]
        items.forEach(context.insert)
        try? context.save()
    }
}
#endif
