import CoreData
import WidgetKit

/// Keeps the widgets' snapshot current: after saves, iCloud changes and pantry switches.
@MainActor
final class WidgetSnapshotWriter {
    private let session: PantrySession
    private var observers: [NSObjectProtocol] = []
    private var lastWritten: Data?

    init(session: PantrySession) {
        self.session = session
        let center = NotificationCenter.default
        let context = session.persistence.viewContext
        for name in [NSManagedObjectContext.didSaveObjectsNotification, NSManagedObjectContext.didMergeChangesObjectIDsNotification] {
            observers.append(center.addObserver(forName: name, object: context, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.write() }
            })
        }
        write()
    }

    func write() {
        let pantry = session.activePantry
        let low = pantry.items
            .filter { $0.isRunningLow }
            .sorted { ($0.quantity.fraction, $0.name.localizedLowercase) < ($1.quantity.fraction, $1.name.localizedLowercase) }
            .map {
                LowItemsSnapshot.Item(
                    id: $0.objectID.uriRepresentation().absoluteString,
                    name: $0.name,
                    fraction: $0.quantity.fraction,
                    levelLabel: $0.quantity.label,
                    count: Int($0.count)
                )
            }
        let snapshot = LowItemsSnapshot(pantryName: pantry.name, items: low, totalItems: pantry.items.count, updated: .now)
        // Only reload widgets when what they show changed.
        var comparable = snapshot
        comparable.updated = .distantPast
        let data = try? JSONEncoder().encode(comparable)
        guard data != lastWritten else { return }
        lastWritten = data
        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
