import SwiftUI
import SwiftData
import UserNotifications

@main
struct MyPantryApp: App {
    let container: ModelContainer
    @State private var storeMonitor: StoreMonitor

    init() {
        let container: ModelContainer
        do {
            container = try ModelContainer(for: PantryItem.self, GroceryStore.self)
        } catch {
            fatalError("Could not open the pantry database: \(error)")
        }
        self.container = container
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-seedSampleData") {
            SampleData.insert(into: container.mainContext)
        }
        #endif
        _storeMonitor = State(initialValue: StoreMonitor(container: container))
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            PantryListView()
                .environment(storeMonitor)
                // Starting at launch also catches geofence events that relaunched the app.
                .task { await storeMonitor.start() }
        }
        .modelContainer(container)
    }
}
