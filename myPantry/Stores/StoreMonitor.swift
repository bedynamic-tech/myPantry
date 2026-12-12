import Foundation
import CoreLocation
import CoreData
import Observation

/// Watches saved stores with geofences and sends a reminder on arrival.
///
/// Uses `CLMonitor`, which keeps working after the app is closed: iOS relaunches the app in the
/// background when a geofence is entered, and `start()` (called at launch) picks the event up.
@MainActor
@Observable
final class StoreMonitor: NSObject {
    static let monitorName = "myPantryStores"
    /// iOS allows at most 20 monitored regions per app.
    static let maxStores = 20
    /// Set while geofences are registered, so they get cleared after the last store is removed.
    static let hadRegionsKey = "storeMonitorHadRegions"

    private(set) var authorization: CLAuthorizationStatus
    private let locationManager = CLLocationManager()
    @ObservationIgnored private var monitor: CLMonitor?
    /// Creating a second CLMonitor with the same name crashes. Launch and an incoming iCloud change
    /// can both get here at once, so every caller waits on this one creation task.
    @ObservationIgnored private var monitorCreation: Task<CLMonitor, Never>?
    @ObservationIgnored private var eventsTask: Task<Void, Never>?
    @ObservationIgnored private let persistence: PersistenceController

    init(persistence: PersistenceController) {
        self.persistence = persistence
        self.authorization = locationManager.authorizationStatus
        super.init()
        locationManager.delegate = self
    }

    var hasAlwaysAccess: Bool { authorization == .authorizedAlways }

    /// Asks for location access. iOS requires "While Using" first, then offers the upgrade to "Always".
    func requestAccess() {
        switch authorization {
        case .notDetermined: locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse: locationManager.requestAlwaysAuthorization()
        default: break
        }
    }

    /// Starts listening for geofence events and syncs regions with the saved stores.
    ///
    /// Only geofences are used: iOS watches them in low-power hardware and wakes the app on arrival.
    /// There is no continuous or background location tracking, and nothing runs with no stores set up.
    func start() async {
        if monitor == nil {
            guard !reminderStores().isEmpty || UserDefaults.standard.bool(forKey: Self.hadRegionsKey) else { return }
            if monitorCreation == nil {
                monitorCreation = Task { await CLMonitor(Self.monitorName) }
            }
            let created = await monitorCreation!.value
            if monitor == nil { monitor = created }
        }
        await sync()
        guard eventsTask == nil, let monitor else { return }
        eventsTask = Task { [weak self] in
            do {
                for try await event in await monitor.events where event.state == .satisfied {
                    await self?.handleArrival(monitorID: event.identifier)
                }
            } catch {
                // The stream ends only if monitoring fails; it restarts on next launch.
            }
        }
    }

    /// Makes the monitored regions match the stores that have reminders turned on.
    func sync() async {
        if monitor == nil {
            // First store added this session: start monitoring now.
            guard !reminderStores().isEmpty else { return }
            await start()
            return
        }
        guard let monitor else { return }
        let stores = reminderStores()
        UserDefaults.standard.set(!stores.isEmpty, forKey: Self.hadRegionsKey)

        let wanted = Dictionary(uniqueKeysWithValues: stores.map { ($0.monitorID, $0) })
        let existing = Set(await monitor.identifiers)

        for id in existing where wanted[id] == nil {
            await monitor.remove(id)
        }
        for (id, store) in wanted {
            let condition = CLMonitor.CircularGeographicCondition(center: store.coordinate, radius: store.radius)
            // Re-adding replaces the old condition, which picks up moved pins or radius changes.
            await monitor.add(condition, identifier: id, assuming: existing.contains(id) ? .unknown : .unsatisfied)
        }
    }

    /// Stores with reminders on, up to the iOS limit.
    private func reminderStores() -> ArraySlice<GroceryStore> {
        let request = NSFetchRequest<GroceryStore>(entityName: "GroceryStore")
        request.predicate = NSPredicate(format: "remindersEnabled == YES")
        return ((try? persistence.viewContext.fetch(request)) ?? [])
            .filter { !$0.monitorID.isEmpty }
            .prefix(Self.maxStores)
    }

    private func handleArrival(monitorID: String) async {
        let request = NSFetchRequest<GroceryStore>(entityName: "GroceryStore")
        request.predicate = NSPredicate(format: "monitorID == %@", monitorID)
        request.fetchLimit = 1
        guard let store = try? persistence.viewContext.fetch(request).first, store.remindersEnabled,
              let pantry = store.pantry else { return }
        if let last = store.lastRemindedAt, Date.now.timeIntervalSince(last) < StoreReminder.cooldown { return }

        let names = PantryItem.itemsToBuy(in: pantry, at: store).map(\.reminderName)
        guard !names.isEmpty else { return }
        store.lastRemindedAt = .now
        persistence.save()
        await StoreReminder.send(storeName: store.name, itemNames: names, identifier: "arrival-\(monitorID)")
    }
}

extension StoreMonitor: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            let wasWhenInUse = self.authorization == .notDetermined && status == .authorizedWhenInUse
            self.authorization = status
            // Go straight on to the "Always" prompt after the first grant.
            if wasWhenInUse { self.locationManager.requestAlwaysAuthorization() }
        }
    }
}
