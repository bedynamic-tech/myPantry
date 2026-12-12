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
    static let monthlyProductID = "tech.mcclain.myPantry.sharing.monthly"
    static let yearlyProductID = "tech.mcclain.myPantry.sharing.yearly"
    /// Both plans are in one subscription group, so either unlocks sharing.
    static let sharingProductIDs = [yearlyProductID, monthlyProductID]
    /// Sharing a pantry is a monthly subscription. People invited to a pantry join free.
    /// An active subscription is needed to start sharing; existing shares keep working if it lapses.
    static let requiresPurchase = true

    private(set) var hasSharingPurchase = false
    private(set) var product: Product?
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    #if DEBUG
    /// Development builds installed outside Xcode can't reach the App Store product,
    /// so the paywall offers a local unlock for testing.
    static let debugUnlockKey = "debugSharingUnlocked"
    var debugUnlocked = UserDefaults.standard.bool(forKey: debugUnlockKey) {
        didSet { UserDefaults.standard.set(debugUnlocked, forKey: Self.debugUnlockKey) }
    }
    var canShare: Bool { !Self.requiresPurchase || hasSharingPurchase || debugUnlocked }
    #else
    var canShare: Bool { !Self.requiresPurchase || hasSharingPurchase }
    #endif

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
               Self.sharingProductIDs.contains(transaction.productID),
               transaction.revocationDate == nil {
                owned = true
            }
        }
        hasSharingPurchase = owned
        if Self.requiresPurchase, product == nil {
            product = try? await Product.products(for: Self.sharingProductIDs).first
        }
    }

    /// Restores a purchase made on another device or before reinstalling.
    func restore() async {
        try? await AppStore.sync()
        await refresh()
    }

    func purchaseSharing() async {
        guard let product, let result = try? await product.purchase() else { return }
        if case .success(.verified(let transaction)) = result {
            await transaction.finish()
            await refresh()
        }
    }
}

// MARK: - Paywall

/// Shown when the owner taps Share Pantry before buying sharing.
struct SharingPaywall: View {
    @Environment(PremiumAccess.self) private var premium
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // Apple's subscription screen: price, terms, Restore and the purchase button are built in.
        SubscriptionStoreView(productIDs: PremiumAccess.sharingProductIDs) {
            VStack(spacing: 14) {
                if let icon = UIImage.appIcon {
                    Image(uiImage: icon)
                        .resizable()
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                Text("Share Your Pantry")
                    .font(.title2.bold())
                Text("Keep a pantry in sync with your partner, family or roommates, so everyone knows what's already at home.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 10) {
                    Label("Changes show up for everyone right away", systemImage: "arrow.triangle.2.circlepath")
                    Label("People you invite join free", systemImage: "person.2")
                    Label("Synced privately through iCloud", systemImage: "lock")
                    Label("Cancel anytime", systemImage: "checkmark.seal")
                }
                .padding(.top, 4)
                #if DEBUG
                Button("Unlock for Testing (Debug Build)") { premium.debugUnlocked = true }
                    .font(.footnote)
                #endif
            }
            .padding()
        }
        .storeButton(.visible, for: .restorePurchases)
        .storeButton(.visible, for: .cancellation)
        .subscriptionStoreControlStyle(.prominentPicker)
        .onInAppPurchaseCompletion { _, _ in await premium.refresh() }
        .onChange(of: premium.canShare) { _, canShare in
            if canShare { dismiss() }
        }
    }
}

// MARK: - App icon for share sheets

extension UIImage {
    /// A full-size, square copy of the app icon (ShareIcon in the asset catalog, rendered from
    /// Icons/Default.icon). The system rounds its corners where it's shown.
    static var appIcon: UIImage? { UIImage(named: "ShareIcon") }
}
