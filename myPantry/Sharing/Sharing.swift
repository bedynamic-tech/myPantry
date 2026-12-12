import SwiftUI
import UIKit
import CloudKit
import CoreData
import StoreKit

// MARK: - Accepting invitations

/// Receives "accept share" events from iOS. SwiftUI apps get these through a scene delegate.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        Task { @MainActor in
            do {
                try await PersistenceController.shared.acceptShare(metadata)
                NotificationCenter.default.post(name: .didAcceptPantryShare, object: nil)
            } catch {
                // The invitation stays in Messages and can be tapped again.
            }
        }
    }
}

extension Notification.Name {
    static let didAcceptPantryShare = Notification.Name("didAcceptPantryShare")
}

// MARK: - Creating a share

/// What `ShareLink` hands to the system share sheet for a pantry.
struct PantryShareItem: Transferable {
    let objectID: NSManagedObjectID
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        CKShareTransferRepresentation { item in
            let persistence = PersistenceController.shared
            return .prepareShare(container: persistence.cloudContainer) {
                try await persistence.makeShare(forPantryWith: item.objectID)
            }
        }
    }
}

// MARK: - Managing an existing share

/// The system screen for seeing who a pantry is shared with, adding people and stopping sharing.
struct CloudSharingView: UIViewControllerRepresentable {
    let share: CKShare
    let title: String

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: PersistenceController.shared.cloudContainer)
        controller.availablePermissions = [.allowReadWrite, .allowPrivate]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(title: title) }

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let title: String
        init(title: String) { self.title = title }

        func itemTitle(for csc: UICloudSharingController) -> String? { title }
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {}
    }
}

// MARK: - Purchase gate

/// Decides whether sharing is available. Sharing will be an in-app purchase later; for now
/// `requiresPurchase` is false so everyone can share while it is being tested.
@MainActor
@Observable
final class PremiumAccess {
    static let sharingProductID = "tech.mcclain.myPantry.sharing"
    static let requiresPurchase = false

    private(set) var hasSharingPurchase = false
    private(set) var product: Product?
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    var canShare: Bool { !Self.requiresPurchase || hasSharingPurchase }

    init() {
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    func refresh() async {
        var owned = false
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement,
               transaction.productID == Self.sharingProductID,
               transaction.revocationDate == nil {
                owned = true
            }
        }
        hasSharingPurchase = owned
        if Self.requiresPurchase, product == nil {
            product = try? await Product.products(for: [Self.sharingProductID]).first
        }
    }

    func purchaseSharing() async {
        guard let product, let result = try? await product.purchase() else { return }
        if case .success(.verified(let transaction)) = result {
            await transaction.finish()
            await refresh()
        }
    }
}

// MARK: - App icon for share sheets

extension UIImage {
    /// The app's Home Screen icon, read from the bundle's icon files.
    static var appIcon: UIImage? {
        guard let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any],
              let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
              let files = primary["CFBundleIconFiles"] as? [String],
              let name = files.last else { return nil }
        return UIImage(named: name)
    }
}
