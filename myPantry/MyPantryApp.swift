import SwiftUI
import CoreData
import UserNotifications

@main
struct MyPantryApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session: PantrySession
    @State private var storeMonitor: StoreMonitor
    @State private var premium = PremiumAccess()
    @State private var widgetWriter: WidgetSnapshotWriter
    @State private var settingsSync: SettingsSync

    init() {
        let persistence = PersistenceController.shared
        let session = PantrySession(persistence: persistence)
        // Bring over anything saved by versions before iCloud sharing.
        LegacyImporter.importIfNeeded(into: persistence, pantry: session.activePantry)
        persistence.shrinkLargePhotosInBackground()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-seedSampleData") {
            SampleData.insert(into: session.activePantry, persistence: persistence)
        }
        #endif
        _session = State(initialValue: session)
        _storeMonitor = State(initialValue: StoreMonitor(persistence: persistence))
        _widgetWriter = State(initialValue: WidgetSnapshotWriter(session: session))
        _settingsSync = State(initialValue: SettingsSync(context: persistence.viewContext))
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            PantryListView()
                .environment(session)
                .environment(storeMonitor)
                .environment(premium)
                .environment(\.managedObjectContext, session.context)
                // Starting at launch also catches geofence events that relaunched the app.
                .task { await storeMonitor.start() }
                .onReceive(NotificationCenter.default.publisher(for: .didAcceptPantryShare)) { _ in
                    Task {
                        // The shared pantry arrives from iCloud shortly after accepting.
                        for _ in 0..<10 {
                            try? await Task.sleep(for: .seconds(1))
                            session.showNewestSharedPantry()
                        }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange)) { _ in
                    Task {
                        await storeMonitor.sync()
                        widgetWriter.write()
                    }
                }
                .onChange(of: session.activePantry) { widgetWriter.write() }
        }
    }
}
