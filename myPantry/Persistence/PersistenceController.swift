import UIKit
import Foundation
import CoreData
import CloudKit

/// Owns the Core Data stack. Two stores back it:
/// - private: your own pantries, synced to your iCloud
/// - shared: pantries other people shared with you
///
/// `NSPersistentCloudKitContainer` mirrors both to CloudKit. Without an iCloud account it works
/// as a local database and starts syncing once the user signs in.
final class PersistenceController: @unchecked Sendable {
    static let cloudContainerID = "iCloud.tech.mcclain.myPantry"

    static let shared = PersistenceController()

    let container: NSPersistentCloudKitContainer
    private(set) var privateStore: NSPersistentStore?
    private(set) var sharedStore: NSPersistentStore?
    let isCloudBacked: Bool

    var viewContext: NSManagedObjectContext { container.viewContext }

    /// - Parameter inMemory: for tests and previews. No files, no CloudKit.
    init(inMemory: Bool = false) {
        container = NSPersistentCloudKitContainer(name: "myPantry", managedObjectModel: PantryModel.shared)
        isCloudBacked = !inMemory

        let directory = URL.applicationSupportDirectory.appending(path: "CloudStore", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let privateDescription: NSPersistentStoreDescription
        let sharedDescription: NSPersistentStoreDescription
        if inMemory {
            privateDescription = NSPersistentStoreDescription(url: URL(fileURLWithPath: "/dev/null").appending(path: UUID().uuidString))
            privateDescription.type = NSInMemoryStoreType
            sharedDescription = NSPersistentStoreDescription(url: URL(fileURLWithPath: "/dev/null").appending(path: UUID().uuidString))
            sharedDescription.type = NSInMemoryStoreType
        } else {
            privateDescription = NSPersistentStoreDescription(url: directory.appending(path: "private.sqlite"))
            privateDescription.configuration = nil
            let privateOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: Self.cloudContainerID)
            privateOptions.databaseScope = .private
            privateDescription.cloudKitContainerOptions = privateOptions

            sharedDescription = NSPersistentStoreDescription(url: directory.appending(path: "shared.sqlite"))
            let sharedOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: Self.cloudContainerID)
            sharedOptions.databaseScope = .shared
            sharedDescription.cloudKitContainerOptions = sharedOptions
        }
        for description in [privateDescription, sharedDescription] {
            description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
            description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        }
        container.persistentStoreDescriptions = [privateDescription, sharedDescription]

        var failed: [NSPersistentStoreDescription] = []
        container.loadPersistentStores { description, error in
            if error != nil { failed.append(description) }
        }
        // If iCloud can't be set up (for example a build without the iCloud entitlement),
        // open the same files as plain local stores so the app still works.
        for description in failed {
            description.cloudKitContainerOptions = nil
            do {
                _ = try container.persistentStoreCoordinator.addPersistentStore(
                    type: NSPersistentStore.StoreType(rawValue: description.type),
                    at: description.url!,
                    options: description.options
                )
            } catch {
                fatalError("Could not open the pantry database: \(error)")
            }
        }
        // Match loaded stores back to their roles by URL.
        for store in container.persistentStoreCoordinator.persistentStores {
            if store.url == privateDescription.url { privateStore = store }
            if store.url == sharedDescription.url { sharedStore = store }
        }

        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
        container.viewContext.transactionAuthor = "app"
        try? container.viewContext.setQueryGenerationFrom(.current)
    }

    func save() {
        let context = viewContext
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            context.rollback()
        }
    }

    // MARK: - Pantries

    /// All pantries the user can see, their own first, then shared ones, by name.
    func allPantries() -> [Pantry] {
        let request = NSFetchRequest<Pantry>(entityName: "Pantry")
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]
        let pantries = (try? viewContext.fetch(request)) ?? []
        return pantries.sorted { a, b in
            let aShared = isFromSharedStore(a), bShared = isFromSharedStore(b)
            if aShared != bShared { return !aShared }
            return (a.createdAt ?? .distantPast) < (b.createdAt ?? .distantPast)
        }
    }

    /// Makes sure there is at least one pantry of your own, and that no item or store is orphaned.
    @discardableResult
    func ensureDefaultPantry(defaults: UserDefaults = .standard) -> Pantry {
        let own = allPantries().filter { !isFromSharedStore($0) }
        let pantry: Pantry
        if let first = own.first {
            pantry = first
        } else {
            pantry = makePantry(named: PantrySession.defaultPantryName)
            // Remember it, so only this device ever removes it as a placeholder.
            defaults.set(pantry.objectID.uriRepresentation(), forKey: Self.placeholderKey)
        }

        // Anything without a pantry (for example from an import) joins the default one.
        for entity in ["PantryItem", "GroceryStore"] {
            let request = NSFetchRequest<NSManagedObject>(entityName: entity)
            request.predicate = NSPredicate(format: "pantry == nil")
            for object in (try? viewContext.fetch(request)) ?? [] where !isFromSharedStore(object) {
                object.setValue(pantry, forKey: "pantry")
            }
        }
        save()
        return pantry
    }

    func makePantry(named name: String) -> Pantry {
        let pantry = Pantry(context: viewContext)
        pantry.name = name
        if let privateStore { viewContext.assign(pantry, to: privateStore) }
        save()
        return pantry
    }

    func isFromSharedStore(_ object: NSManagedObject) -> Bool {
        guard let sharedStore else { return false }
        return object.objectID.persistentStore == sharedStore
    }

    /// The empty "My Pantry" this device made before iCloud delivered the account's pantries.
    static let placeholderKey = "placeholderPantryURI"

    // MARK: - Photo size

    /// Photos saved by earlier versions were JPEGs, some full size. Converts any photo that isn't
    /// HEIC yet, or is still large, the same way new photos are saved, keeping it only if it's smaller.
    /// Photos already converted are skipped, so running this again is cheap.
    func shrinkLargePhotos(over limit: Int = 250_000, in context: NSManagedObjectContext? = nil) {
        let context = context ?? viewContext
        let request = NSFetchRequest<PantryItem>(entityName: "PantryItem")
        request.predicate = NSPredicate(format: "photoData != nil")
        var changed = false
        for item in (try? context.fetch(request)) ?? [] {
            guard let data = item.photoData, !Self.isHEIC(data) || data.count > limit,
                  let small = UIImage(data: data)?.pantryPhotoData(), small.count < data.count else { continue }
            item.photoData = small
            changed = true
        }
        if changed { try? context.save() }
    }

    /// Runs `shrinkLargePhotos` on a background context, so launch isn't held up by image encoding.
    func shrinkLargePhotosInBackground() {
        container.performBackgroundTask { context in
            context.mergePolicy = NSMergePolicy.mergeByPropertyObjectTrump
            self.shrinkLargePhotos(in: context)
        }
    }

    static func isHEIC(_ data: Data) -> Bool {
        data.count > 12 && String(decoding: data[4..<12], as: UTF8.self).hasPrefix("ftyphei")
    }

    // MARK: - Leftover share zones

    /// Sharing a pantry moves it, with its items and stores, into its own iCloud zone. If the share is
    /// later stopped, the pantry stays in that zone, and the owner's other devices may never download
    /// it. This copies such pantries back into the regular zone, so every device on the account sees them.
    /// Returns the copies, keyed by the original pantry's object ID.
    ///
    /// Looking up a record's zone waits for iCloud setup, which can take a while on a fresh install,
    /// so the lookups run off the main thread. Doing them on launch froze the app until iOS ended it.
    @MainActor
    func moveOutOfInactiveShareZones() async -> [NSManagedObjectID: Pantry] {
        guard isCloudBacked, let privateStore else { return [:] }
        nonisolated(unsafe) let store = privateStore   // Only read in the lookup.
        let ids = await Task.detached { self.inactiveShareZonePantryIDs(in: store) }.value
        var moved: [NSManagedObjectID: Pantry] = [:]
        for id in ids {
            guard let pantry = try? viewContext.existingObject(with: id) as? Pantry, !pantry.isDeleted else { continue }
            moved[id] = deepCopy(pantry, into: privateStore)
            viewContext.delete(pantry)   // Its items and stores go with it (cascade).
        }
        if !moved.isEmpty { save() }
        return moved
    }

    private nonisolated func inactiveShareZonePantryIDs(in store: NSPersistentStore) -> [NSManagedObjectID] {
        let context = container.newBackgroundContext()
        var ids: [NSManagedObjectID] = []
        context.performAndWait {
            let request = NSFetchRequest<NSManagedObjectID>(entityName: "Pantry")
            request.resultType = .managedObjectIDResultType
            request.affectedStores = [store]
            ids = (try? context.fetch(request)) ?? []
        }
        let inShareZones = ids.filter {
            container.recordID(for: $0)?.zoneID.zoneName.hasPrefix("com.apple.coredata.cloudkit.share.") == true
        }
        guard !inShareZones.isEmpty else { return [] }
        let shares = (try? container.fetchShares(matching: inShareZones)) ?? [:]
        return inShareZones.filter { shares[$0] == nil }
    }

    private func deepCopy(_ pantry: Pantry, into store: NSPersistentStore) -> Pantry {
        func copyAttributes(of source: NSManagedObject) -> NSManagedObject {
            let copy = NSManagedObject(entity: source.entity, insertInto: viewContext)
            viewContext.assign(copy, to: store)
            for name in source.entity.attributesByName.keys {
                copy.setValue(source.value(forKey: name), forKey: name)
            }
            return copy
        }
        let newPantry = copyAttributes(of: pantry) as! Pantry
        var storeCopies: [NSManagedObjectID: NSManagedObject] = [:]
        for groceryStore in pantry.stores {
            let copy = copyAttributes(of: groceryStore)
            copy.setValue(newPantry, forKey: "pantry")
            storeCopies[groceryStore.objectID] = copy
        }
        for item in pantry.items {
            let copy = copyAttributes(of: item)
            copy.setValue(newPantry, forKey: "pantry")
            let linked = (item.value(forKey: "stores") as? Set<NSManagedObject>) ?? []
            copy.setValue(Set(linked.compactMap { storeCopies[$0.objectID] }), forKey: "stores")
        }
        return newPantry
    }

    // MARK: - Sharing

    func existingShare(for pantry: Pantry) -> CKShare? {
        guard isCloudBacked else { return nil }
        return (try? container.fetchShares(matching: [pantry.objectID]))?[pantry.objectID]
    }

    /// Creates a share for the pantry with this ID. Its items and stores move into the share with it.
    @MainActor
    func makeShare(forPantryWith objectID: NSManagedObjectID) async throws -> CKShare {
        guard let pantry = try viewContext.existingObject(with: objectID) as? Pantry else {
            throw CocoaError(.coreData)
        }
        return try await makeShare(for: pantry)
    }

    @MainActor
    func makeShare(for pantry: Pantry) async throws -> CKShare {
        let (_, share, _) = try await container.share([pantry], to: nil)
        share[CKShare.SystemFieldKey.title] = pantry.name
        // Shown in the invite and in the sharing screen.
        share[CKShare.SystemFieldKey.thumbnailImageData] = Self.shareThumbnail
        if let privateStore {
            return (try? await container.persistUpdatedShare(share, in: privateStore)) ?? share
        }
        return share
    }

    /// The app icon at 512 points, small enough to store on the share record.
    static let shareThumbnail: Data? = {
        guard let icon = UIImage.appIcon else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512), format: format)
            .image { _ in icon.draw(in: CGRect(x: 0, y: 0, width: 512, height: 512)) }
            .jpegData(compressionQuality: 0.85)
    }()

    /// Adds or updates the app icon on shares made before it was included, so the sharing screen shows it.
    @MainActor
    func addIconIfMissing(to share: CKShare) async -> CKShare {
        guard let data = Self.shareThumbnail,
              share[CKShare.SystemFieldKey.thumbnailImageData] as? Data != data,
              share.currentUserParticipant == share.owner,
              let privateStore else { return share }
        share[CKShare.SystemFieldKey.thumbnailImageData] = data
        return (try? await container.persistUpdatedShare(share, in: privateStore)) ?? share
    }

    /// Whether the current user can edit a shared pantry (owners always can).
    func canEdit(_ object: NSManagedObject) -> Bool {
        container.canUpdateRecord(forManagedObjectWith: object.objectID)
    }

    /// Whether the current user owns this pantry (it lives in their private store).
    func isOwner(of pantry: Pantry) -> Bool {
        guard let share = existingShare(for: pantry) else { return true }
        return share.currentUserParticipant == share.owner
    }

    func acceptShare(_ metadata: CKShare.Metadata) async throws {
        guard let sharedStore else { return }
        try await container.acceptShareInvitations(from: [metadata], into: sharedStore)
    }

    var cloudContainer: CKContainer { CKContainer(identifier: Self.cloudContainerID) }
}
