import Foundation
import CoreData
import Observation

/// Which pantry is on screen, plus the list of pantries to switch between.
@MainActor
@Observable
final class PantrySession {
    /// Name of the pantry made on first launch, in the user's language.
    nonisolated static var defaultPantryName: String { String(localized: "My Pantry") }

    static let activeKey = "activePantryURI"

    let persistence: PersistenceController
    private(set) var pantries: [Pantry] = []
    private(set) var activePantry: Pantry

    @ObservationIgnored private var remoteChangeTask: Task<Void, Never>?
    @ObservationIgnored private var cloudEventTask: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    init(persistence: PersistenceController, defaults: UserDefaults = .standard) {
        self.persistence = persistence
        self.defaults = defaults
        self.activePantry = persistence.ensureDefaultPantry(defaults: defaults)
        refresh()
        observeRemoteChanges()
        observeCloudKitEvents()
    }

    var context: NSManagedObjectContext { persistence.viewContext }

    /// Reloads the pantry list, for example after iCloud brings in a shared pantry.
    func refresh() {
        removeEmptyDuplicateDefaults()
        pantries = persistence.allPantries()
        if let uri = defaults.url(forKey: Self.activeKey),
           let match = pantries.first(where: { $0.objectID.uriRepresentation() == uri }) {
            activePantry = match
        } else if !pantries.contains(activePantry) || activePantry.isDeleted {
            activePantry = persistence.ensureDefaultPantry(defaults: defaults)
            pantries = persistence.allPantries()
        }
    }

    /// A new device makes an empty "My Pantry" before iCloud delivers the real one.
    /// Once another pantry of the same name arrives, this device drops its own empty placeholder.
    /// Only the device that made a placeholder removes it; otherwise two devices that each made one
    /// would keep deleting the other's and recreating their own.
    private func removeEmptyDuplicateDefaults() {
        guard let uri = defaults.url(forKey: PersistenceController.placeholderKey) else { return }
        let own = persistence.allPantries().filter { !persistence.isFromSharedStore($0) && $0.name == Self.defaultPantryName }
        guard own.count > 1,
              let placeholder = own.first(where: { $0.objectID.uriRepresentation() == uri }) else { return }
        guard placeholder.items.isEmpty && placeholder.stores.isEmpty else {
            // It has been used, so it's a real pantry now.
            defaults.removeObject(forKey: PersistenceController.placeholderKey)
            return
        }
        persistence.viewContext.delete(placeholder)
        persistence.save()
        defaults.removeObject(forKey: PersistenceController.placeholderKey)
    }

    func select(_ pantry: Pantry) {
        activePantry = pantry
        defaults.set(pantry.objectID.uriRepresentation(), forKey: Self.activeKey)
    }

    @discardableResult
    func addPantry(named name: String) -> Pantry {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let pantry = persistence.makePantry(named: trimmed.isEmpty ? String(localized: "New Pantry") : trimmed)
        refresh()
        select(pantry)
        return pantry
    }

    func rename(_ pantry: Pantry, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        pantry.name = trimmed
        persistence.save()
        refresh()
    }

    /// Deletes a pantry you own, with its items and stores. You always keep at least one.
    func delete(_ pantry: Pantry) {
        context.delete(pantry)
        persistence.save()
        if activePantry == pantry {
            defaults.removeObject(forKey: Self.activeKey)
        }
        refresh()
    }

    func isShared(_ pantry: Pantry) -> Bool {
        persistence.isFromSharedStore(pantry) || persistence.existingShare(for: pantry) != nil
    }

    /// After accepting an invitation, switch to the newly shared pantry once it arrives.
    func showNewestSharedPantry() {
        refresh()
        if let shared = pantries.last(where: { persistence.isFromSharedStore($0) }) {
            select(shared)
        }
    }

    /// After iCloud finishes setting up or bringing in changes, move any pantry left behind in a
    /// stopped share's zone. Never on the launch path: the zone lookups wait for iCloud.
    private func observeCloudKitEvents() {
        cloudEventTask = Task { [weak self] in
            for await note in NotificationCenter.default.notifications(named: NSPersistentCloudKitContainer.eventChangedNotification) {
                guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                        as? NSPersistentCloudKitContainer.Event,
                      event.endDate != nil, event.succeeded, event.type != .export,
                      let self else { continue }
                let moved = await self.persistence.moveOutOfInactiveShareZones()
                guard !moved.isEmpty else { continue }
                if let copy = moved[self.activePantry.objectID] { self.select(copy) }
                self.refresh()
            }
        }
    }

    private func observeRemoteChanges() {
        remoteChangeTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSPersistentStoreRemoteChange) {
                // Remote changes arrive in bursts; give them a moment to merge.
                try? await Task.sleep(for: .milliseconds(300))
                self?.refresh()
            }
        }
    }
}
