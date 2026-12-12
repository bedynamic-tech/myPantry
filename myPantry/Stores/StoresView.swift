import SwiftUI
import CoreData
import MapKit
import CoreLocation

/// Lists the stores the user shops at and the permissions arrival reminders need.
struct StoresView: View {
    let pantry: Pantry
    @Environment(\.managedObjectContext) private var context
    @Environment(StoreMonitor.self) private var monitor
    @FetchRequest private var stores: FetchedResults<GroceryStore>

    init(pantry: Pantry) {
        self.pantry = pantry
        _stores = FetchRequest(
            sortDescriptors: [NSSortDescriptor(key: "name", ascending: true, selector: #selector(NSString.localizedCaseInsensitiveCompare(_:)))],
            predicate: NSPredicate(format: "pantry == %@", pantry)
        )
    }
    @State private var showAdd = false
    @State private var testSent = false

    var body: some View {
            List {
                Section {
                    Text("When you arrive at one of these stores, myPantry sends a notification listing items that are low or empty.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    permissionRow
                }

                Section("Your Stores") {
                    if stores.isEmpty {
                        Text("No stores yet. Tap + to add where you shop.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(stores) { store in
                        StoreRow(store: store) { Task { await monitor.sync() } }
                    }
                    .onDelete(perform: delete)
                }

                if !stores.isEmpty {
                    Section {
                        if stores.count == 1, let store = stores.first {
                            Button("Send Test Notification") { Task { await sendTest(at: store) } }
                        } else {
                            // Each store gets its own list, since items can be set to specific stores.
                            Menu("Send Test Notification") {
                                ForEach(stores) { store in
                                    Button(store.name) { Task { await sendTest(at: store) } }
                                }
                            }
                        }
                    } footer: {
                        Text(testSent
                             ? "Sent. If nothing appeared, check notification settings or mark an item as low first."
                             : "Shows the reminder you would get at a store right now, including only items set to that store or to any store.")
                    }
                }
            }
            .navigationTitle("Stores")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showAdd = true } label: { Label("Add Store", systemImage: "plus") }
                        .disabled(stores.count >= StoreMonitor.maxStores)
                }
            }
            .sheet(isPresented: $showAdd) {
                AddStoreView(pantry: pantry) { Task { await monitor.sync() } }
            }
    }

    @ViewBuilder
    private var permissionRow: some View {
        switch monitor.authorization {
        case .authorizedAlways:
            Label("Location access: Always", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .notDetermined, .authorizedWhenInUse:
            Button {
                monitor.requestAccess()
                Task { await StoreReminder.requestAuthorization() }
            } label: {
                Label("Allow location \"Always\" for arrival reminders", systemImage: "location")
            }
        default:
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("Location is off. Open Settings to allow \"Always\".", systemImage: "location.slash")
            }
            .foregroundStyle(.orange)
        }
    }

    private func delete(_ offsets: IndexSet) {
        for index in offsets { context.delete(stores[index]) }
        try? context.save()
        Task { await monitor.sync() }
    }

    private func sendTest(at store: GroceryStore) async {
        await StoreReminder.requestAuthorization()
        let names = PantryItem.itemsToBuy(in: pantry, at: store).map(\.reminderName)
        await StoreReminder.send(
            storeName: store.name,
            itemNames: names.isEmpty ? [String(localized: "(nothing to pick up here right now)")] : names,
            identifier: "test-reminder"
        )
        testSent = true
    }
}

private struct StoreRow: View {
    @ObservedObject var store: GroceryStore
    @Environment(\.managedObjectContext) private var context
    var onChange: () -> Void

    var body: some View {
        Toggle(isOn: $store.remindersEnabled) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.name)
                if !store.address.isEmpty {
                    Text(store.address).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of: store.remindersEnabled) {
            try? context.save()
            onChange()
        }
    }
}

/// Search Apple Maps for a store and save it.
struct AddStoreView: View {
    let pantry: Pantry
    var onSave: () -> Void

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var isSearching = false
    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Map(position: $position) {
                    UserAnnotation()
                    ForEach(results, id: \.self) { item in
                        Marker(item.name ?? "Store", coordinate: item.location.coordinate)
                    }
                }
                .frame(height: 220)

                List(results, id: \.self) { item in
                    Button { save(item) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name ?? String(localized: "Unnamed")).foregroundStyle(.primary)
                            Text(address(of: item)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .overlay {
                    if isSearching {
                        ProgressView()
                    } else if results.isEmpty {
                        ContentUnavailableView(
                            "Find a store",
                            systemImage: "storefront",
                            description: Text("Search for the grocery stores you shop at, like \"Kroger\" or \"Costco\".")
                        )
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Store name or address")
            .onSubmit(of: .search) { Task { await search() } }
            .navigationTitle("Add Store")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        defer { isSearching = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        request.resultTypes = .pointOfInterest
        if let location = CLLocationManager().location {
            request.region = MKCoordinateRegion(center: location.coordinate, latitudinalMeters: 30_000, longitudinalMeters: 30_000)
        }
        let response = try? await MKLocalSearch(request: request).start()
        results = response?.mapItems ?? []
        if !results.isEmpty { position = .automatic }
    }

    private func address(of item: MKMapItem) -> String {
        item.address?.shortAddress ?? item.address?.fullAddress ?? ""
    }

    private func save(_ item: MKMapItem) {
        GroceryStore(
            context: context,
            name: item.name ?? "Store",
            address: address(of: item),
            coordinate: item.location.coordinate,
            pantry: pantry
        )
        try? context.save()
        onSave()
        dismiss()
    }
}
