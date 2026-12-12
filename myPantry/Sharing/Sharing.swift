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
    static let monthlyProductID = "MPPlusMonthly"
    static let yearlyProductID = "MPPlusYearly"
    /// Both plans are in one subscription group, so either unlocks sharing.
    static let sharingProductIDs = [yearlyProductID, monthlyProductID]
    /// Sharing a pantry is a monthly subscription. People invited to a pantry join free.
    /// An active subscription is needed to start sharing; existing shares keep working if it lapses.
    static let requiresPurchase = true

    private(set) var hasSharingPurchase = false
    /// The plan the user is on, and when it renews or ends. Nil when not subscribed.
    private(set) var activePlanID: String?
    private(set) var renewalDate: Date?
    private(set) var willAutoRenew = true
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
        var active: StoreKit.Transaction?
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement,
               Self.sharingProductIDs.contains(transaction.productID),
               transaction.revocationDate == nil {
                active = transaction
            }
        }
        hasSharingPurchase = active != nil
        activePlanID = active?.productID
        renewalDate = active?.expirationDate
        willAutoRenew = true
        if let active, let status = await active.subscriptionStatus,
           case .verified(let info) = status.renewalInfo {
            willAutoRenew = info.willAutoRenew
        }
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
                // A grid keeps the text in one column whatever the icon widths are.
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    feature("People you invite join free")
                    feature("Synced privately through iCloud")
                    feature("Cancel anytime")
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
        .subscriptionStorePolicyDestination(url: SubscriptionSection.privacyURL, for: .privacyPolicy)
        .subscriptionStorePolicyDestination(url: SubscriptionSection.termsURL, for: .termsOfService)
        .storeButton(.visible, for: .cancellation)
        .subscriptionStoreControlStyle(.prominentPicker)
        .onInAppPurchaseCompletion { _, _ in await premium.refresh() }
        .onChange(of: premium.canShare) { _, canShare in
            if canShare { dismiss() }
        }
    }

    private func feature(_ title: LocalizedStringKey) -> some View {
        GridRow {
            Image(systemName: "checkmark")
                .fontWeight(.semibold)
                .foregroundStyle(.tint)
                .gridColumnAlignment(.center)
            Text(title)
        }
    }
}

// MARK: - Subscription settings

/// Settings section to see the current plan, manage or cancel it, restore, and read the terms.
struct SubscriptionSection: View {
    @Environment(PremiumAccess.self) private var premium
    /// Owned by the screen, not this section: a sheet attached to a List section is torn down
    /// whenever the list redraws, which closed the plans sheet right after it opened.
    @Binding var showManage: Bool
    @Binding var showPaywall: Bool
    @State private var isRestoring = false

    static let privacyURL = URL(string: "https://checkmypantry.app/privacy/")!
    static let termsURL = URL(string: "https://checkmypantry.app/terms/")!

    var body: some View {
        Section {
            if let plan = premium.activePlanID {
                LabeledContent("Plan", value: plan == PremiumAccess.yearlyProductID
                               ? String(localized: "Pantry Sharing, Yearly")
                               : String(localized: "Pantry Sharing, Monthly"))
                if let date = premium.renewalDate {
                    LabeledContent(premium.willAutoRenew ? "Renews" : "Ends",
                                   value: date.formatted(date: .abbreviated, time: .omitted))
                }
                Button("Manage Subscription") { showManage = true }
            } else {
                LabeledContent("Plan", value: String(localized: "Free"))
                Button("See Pantry Sharing Plans") { showPaywall = true }
            }
            Button {
                Task {
                    isRestoring = true
                    await premium.restore()
                    isRestoring = false
                }
            } label: {
                LabeledContent {
                    if isRestoring { ProgressView() }
                } label: {
                    Text("Restore Purchases")
                }
            }
            .disabled(isRestoring)
            Link("Privacy Policy", destination: Self.privacyURL)
            Link("Terms of Use", destination: Self.termsURL)
        } header: {
            Text("Subscription")
        } footer: {
            Text("Pantry Sharing lets you share a pantry. People you invite join free. Manage or cancel anytime in your Apple Account.")
        }
    }
}

// MARK: - App icon for share sheets

extension UIImage {
    /// A full-size, square copy of the app icon (ShareIcon in the asset catalog, rendered from
    /// Icons/Default.icon). The system rounds its corners where it's shown.
    static var appIcon: UIImage? { UIImage(named: "ShareIcon") }
}
