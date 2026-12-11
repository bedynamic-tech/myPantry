#if DEBUG
import CoreData

/// Example items for the simulator. Launch with the argument -seedSampleData.
@MainActor
enum SampleData {
    static func insert(into pantry: Pantry, persistence: PersistenceController) {
        guard pantry.items.isEmpty else { return }
        let context = persistence.viewContext
        let creamer = PantryItem(context: context, name: "Coffee Mate Original Liquid Coffee Creamer", category: .beverages, quantity: .half, pantry: pantry)
        creamer.count = 2
        creamer.usualBuy = 2
        PantryItem(context: context, name: "Ground Cumin", category: .spices, quantity: .quarter, pantry: pantry)
        PantryItem(context: context, name: "McCormick Smoked Paprika", category: .spices, quantity: .threeQuarters, pantry: pantry)
        PantryItem(context: context, name: "Barilla Spaghetti No. 5", category: .pastaAndNoodles, quantity: .full, pantry: pantry)
        PantryItem(context: context, name: "Jasmine Rice", category: .grainsAndRice, quantity: .half, lowThreshold: .half, pantry: pantry)
        PantryItem(context: context, name: "King Arthur Unbleached All-Purpose Flour", category: .baking, quantity: .empty, pantry: pantry)
        persistence.save()
    }
}
#endif
