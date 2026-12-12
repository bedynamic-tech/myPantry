import SwiftUI
import CoreData
import CloudKit

/// How each row on the main list shows the amount left.
enum QuantityDisplay: String, CaseIterable, Identifiable {
    case level
    case fraction

    static let storageKey = "quantityDisplay"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .level: String(localized: "Level")
        case .fraction: String(localized: "Fraction")
        }
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PantrySession.self) private var session
    @Environment(PremiumAccess.self) private var premium
    @AppStorage(QuantityDisplay.storageKey) private var display: QuantityDisplay = .level
    @AppStorage(ExpirationReminder.daysBeforeKey) private var expiryDays = ExpirationReminder.defaultDaysBefore
    @Environment(\.managedObjectContext) private var context
    @State private var share: CKShare?
    @State private var showSharingManager = false
    @State private var confirmDelete = false
    @State private var showPaywall = false
    @State private var showManageSubscription = false

    private var pantry: Pantry { session.activePantry }
    private var persistence: PersistenceController { session.persistence }

    var body: some View {
        NavigationStack {
            Form {
                pantrySection

                Section {
                    Picker("Show Amount As", selection: $display) {
                        ForEach(QuantityDisplay.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Pantry List")
                } footer: {
                    Text(display == .level
                         ? "Each item shows a small gauge of how full it is."
                         : "Each item shows how much is left, such as 3/4.")
                }

                Section {
                    Picker("Remind Me", selection: $expiryDays) {
                        ForEach(ExpirationReminder.dayChoices, id: \.self) { Text(ExpirationReminder.describe($0)).tag($0) }
                    }
                    .onChange(of: expiryDays) {
                        Task { await ExpirationReminder.rescheduleAll(in: context) }
                    }
                } header: {
                    Text("Expiration Reminders")
                } footer: {
                    Text("When to get a reminder about items with a Best By date. Reminders arrive at 9 AM.")
                }

                Section {
                    NavigationLink {
                        StoresView(pantry: pantry)
                    } label: {
                        LabeledContent {
                            Text(pantry.stores.isEmpty ? "None" : "\(pantry.stores.count)")
                        } label: {
                            Label("Stores", systemImage: "storefront")
                        }
                    }
                } header: {
                    Text("Store Reminders")
                } footer: {
                    Text("Get a notification about low items in \(pantry.name) when you arrive at a store you shop at.")
                }

                if persistence.isCloudBacked {
                    SubscriptionSection(showManage: $showManageSubscription, showPaywall: $showPaywall)
                }

                Section {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: pantry.objectID) {
                share = persistence.existingShare(for: pantry)
                if let existing = share { share = await persistence.addIconIfMissing(to: existing) }
            }
            .sheet(isPresented: $showSharingManager, onDismiss: {
                share = persistence.existingShare(for: pantry)
                session.refresh()
            }) {
                if let share {
                    CloudSharingView(share: share, title: pantry.name)
                        .ignoresSafeArea()
                }
            }
            .sheet(isPresented: $showPaywall) { SharingPaywall() }
            .manageSubscriptionsSheet(isPresented: $showManageSubscription)
            .onChange(of: showManageSubscription) { _, showing in
                if !showing { Task { await premium.refresh() } }
            }
            .confirmationDialog("Delete \(pantry.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Pantry", role: .destructive) {
                    session.delete(pantry)
                }
            } message: {
                Text("This deletes every item and store in it, on all your devices.")
            }
        }
    }

    @ViewBuilder
    private var pantrySection: some View {
        let isOwner = !persistence.isFromSharedStore(pantry)
        Section {
            LabeledContent("Name", value: pantry.name)
            if !persistence.isCloudBacked {
                EmptyView()
            } else if let share {
                // Managing an existing share never needs the purchase, so owners can always stop sharing.
                Button {
                    showSharingManager = true
                } label: {
                    LabeledContent {
                        Text(participantSummary(share))
                    } label: {
                        Label(isOwner ? "Manage Sharing" : "Shared With You", systemImage: "person.2.fill")
                    }
                }
            } else if isOwner && premium.canShare {
                ShareLink(
                    item: PantryShareItem(objectID: pantry.objectID, name: pantry.name),
                    preview: SharePreview(pantry.name, image: UIImage.appIcon.map(Image.init(uiImage:)) ?? Image(systemName: "cabinet"))
                ) {
                    Label("Share Pantry", systemImage: "person.2")
                }
            } else if isOwner {
                Button { showPaywall = true } label: {
                    Label("Share Pantry", systemImage: "person.2")
                }
            }
            if isOwner && session.pantries.filter({ !persistence.isFromSharedStore($0) }).count > 1 {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("Delete Pantry", systemImage: "trash")
                }
            }
        } header: {
            Text("Current Pantry")
        } footer: {
            Text(isOwner
                 ? "Share a pantry to keep it in sync with someone else, like a partner or roommate. Rename or switch pantries from the menu at the top of the list."
                 : "Someone shared this pantry with you. Changes you make show up for everyone in it.")
        }
    }

    private func participantSummary(_ share: CKShare) -> String {
        let others = share.participants.filter { $0 != share.currentUserParticipant }
        switch others.count {
        case 0: return String(localized: "Invite pending")
        case 1:
            let name = others[0].userIdentity.nameComponents.map { PersonNameComponentsFormatter.localizedString(from: $0, style: .short) }
            return name ?? String(localized: "1 person")
        default: return String(localized: "\(others.count) people")
        }
    }
}
