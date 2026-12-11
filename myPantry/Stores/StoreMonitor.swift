import Foundation
import CoreLocation
import SwiftData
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

    private(set) var authorization: CLAuthorizationStatus
    private let locationManager = CLLocationManager()
    @ObservationIgnored private var monitor: CLMonitor?
    @ObservationIgnored private var eventsTask: Task<Void, Never>?
    @ObservationIgnored private let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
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
    func start() async {
        if monitor == nil {
            monitor = await CLMonitor(Self.monitorName)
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
        guard let monitor else { return }
        let context = ModelContext(container)
        let stores = ((try? context.fetch(FetchDescriptor<GroceryStore>())) ?? [])
            .filter(\.remindersEnabled)
            .prefix(Self.maxStores)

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

    private func handleArrival(monitorID: String) async {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<GroceryStore>(predicate: #Predicate { $0.monitorID == monitorID })
        descriptor.fetchLimit = 1
        guard let store = try? context.fetch(descriptor).first, store.remindersEnabled else { return }
        if let last = store.lastRemindedAt, Date.now.timeIntervalSince(last) < StoreReminder.cooldown { return }

        let names = PantryItem.itemsToBuy(at: store, in: context).map(\.reminderName)
        guard !names.isEmpty else { return }
        store.lastRemindedAt = .now
        try? context.save()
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
