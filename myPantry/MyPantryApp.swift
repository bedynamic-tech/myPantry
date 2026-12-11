import SwiftUI
import SwiftData

@main
struct MyPantryApp: App {
    var body: some Scene {
        WindowGroup {
            PantryListView()
        }
        .modelContainer(for: PantryItem.self)
    }
}
