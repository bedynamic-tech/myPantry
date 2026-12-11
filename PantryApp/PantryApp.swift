import SwiftUI
import SwiftData

@main
struct PantryApp: App {
    var body: some Scene {
        WindowGroup {
            PantryListView()
        }
        .modelContainer(for: PantryItem.self)
    }
}
