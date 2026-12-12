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
                try container.persistentStoreCoordinator.addPersistentStore(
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
    func ensureDefaultPantry() -> Pantry {
        let own = allPantries().filter { !isFromSharedStore($0) }
        let pantry = own.first ?? makePantry(named: PantrySession.defaultPantryName)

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
