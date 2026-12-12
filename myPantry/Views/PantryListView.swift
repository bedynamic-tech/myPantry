import SwiftUI
import CoreData

/// Home screen. Built for the in-store question: "Do I already have this?"
struct PantryListView: View {
    @Environment(PantrySession.self) private var session

    @State private var searchText = ""
    @State private var showLowOnly = false
    @State private var categoryFilter: ItemCategory?
    @State private var path: [PantryItem] = []
    @State private var isScanning = false
    @State private var editorRoute: EditorRoute?
    @State private var scanResult: PantryItem?
    @State private var showSettings = false
    @State private var searchRoute: SearchRoute?
    @State private var isLookingUp = false
    /// Set when a scan found nothing (or the user had no barcode); shows Enter Manually / Search.
    @State private var addChoices: AddChoices?
    @State private var nameAlert: PantryNameAlert?
    @State private var pantryName = ""
    private let lookup: any ProductLookup = OpenFoodFactsLookup()

    /// Categories that have items in this pantry, plus the current filter so it can be seen.
    private var filterCategories: [ItemCategory] {
        let present = Set(session.activePantry.items.map(\.category))
        return ItemCategory.sorted.filter { present.contains($0) || $0 == categoryFilter }
    }

    var body: some View {
        NavigationStack(path: $path) {
            PantryItemsList(pantry: session.activePantry, searchText: searchText, showLowOnly: showLowOnly, category: categoryFilter, path: $path)
                // Rebuild the list when switching pantries.
                .id(session.activePantry.objectID)
                .navigationTitle(session.activePantry.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarTitleMenu { pantryMenu }
                .navigationDestination(for: PantryItem.self) { item in
                    ItemEditorView(mode: .edit(item))
                }
                .searchable(text: $searchText, prompt: "Do I have...?")
                .onOpenURL { url in
                    // From the Running Low widget.
                    if url == LowItemsSnapshot.deepLink {
                        searchText = ""
                        categoryFilter = nil
                        showLowOnly = true
                    }
                }
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button { showSettings = true } label: {
                            Label("Settings", systemImage: "gearshape")
                        }
                        Toggle(isOn: $showLowOnly) {
                            Label("Running low", systemImage: "exclamationmark.circle")
                        }
                        .toggleStyle(.button)
                        .accessibilityHint("Shows only items that are running low")
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Menu {
                            Picker("Category", selection: $categoryFilter) {
                                Label("All Categories", systemImage: "square.grid.2x2").tag(ItemCategory?.none)
                                Section {
                                    ForEach(filterCategories) { category in
                                        Label(category.label, systemImage: category.symbol).tag(Optional(category))
                                    }
                                }
                            }
                        } label: {
                            Label("Filter by Category",
                                  systemImage: categoryFilter == nil
                                    ? "line.3.horizontal.decrease"
                                    : "line.3.horizontal.decrease.circle.fill")
                        }
                        Button { isScanning = true } label: {
                            Label("Add Item", systemImage: "plus")
                        }
                        .disabled(isLookingUp || !session.persistence.canEdit(session.activePantry))
                    }
                }
                .overlay {
                    if isLookingUp {
                        ProgressView("Looking up product...")
                            .padding()
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .sheet(isPresented: $isScanning) {
                    BarcodeScannerView(onScan: handleScan, onNoBarcode: {
                        presentLater { searchRoute = SearchRoute(barcode: nil) }
                    })
                }
                .confirmationDialog(
                    addChoices?.barcode == nil ? "Add an item without a barcode" : "No product found for this barcode",
                    isPresented: Binding(get: { addChoices != nil }, set: { if !$0 { addChoices = nil } }),
                    titleVisibility: .visible,
                    presenting: addChoices
                ) { choices in
                    Button("Enter Manually") {
                        editorRoute = EditorRoute(mode: .new(barcode: choices.barcode))
                    }
                    Button("Search") {
                        searchRoute = SearchRoute(barcode: choices.barcode)
                    }
                    Button("Cancel", role: .cancel) {}
                }
                .alert(nameAlert?.title ?? "", isPresented: Binding(get: { nameAlert != nil }, set: { if !$0 { nameAlert = nil } }), presenting: nameAlert) { alert in
                    TextField("Pantry Name", text: $pantryName)
                    Button("Cancel", role: .cancel) {}
                    Button(alert.confirmTitle) { finishNameAlert(alert) }
                }
                .sheet(item: $editorRoute) { route in
                    NavigationStack { ItemEditorView(mode: route.mode) }
                }
                .sheet(item: $searchRoute) { route in
                    ProductSearchView(barcode: route.barcode)
                }
                .sheet(isPresented: $showSettings) {
                    SettingsView()
                }
                .sheet(item: $scanResult) { item in
                    AlreadyHaveItView(item: item)
                        .presentationDetents([.medium, .large])
                }
        }
    }

    /// The menu under the title: switch pantries, add one, or rename the current one.
    @ViewBuilder
    private var pantryMenu: some View {
        Picker("Pantry", selection: Binding(get: { session.activePantry }, set: { session.select($0) })) {
            ForEach(session.pantries, id: \.objectID) { pantry in
                Label(pantry.name, systemImage: session.isShared(pantry) ? "person.2" : "cabinet")
                    .tag(pantry)
            }
        }
        Button { showNameAlert(.new) } label: {
            Label("New Pantry", systemImage: "plus")
        }
        if session.persistence.canEdit(session.activePantry) {
            Button { showNameAlert(.rename) } label: {
                Label("Rename", systemImage: "pencil")
            }
        }
    }

    private func showNameAlert(_ alert: PantryNameAlert) {
        pantryName = alert == .rename ? session.activePantry.name : ""
        nameAlert = alert
    }

    private func finishNameAlert(_ alert: PantryNameAlert) {
        switch alert {
        case .new: session.addPantry(named: pantryName)
        case .rename: session.rename(session.activePantry, to: pantryName)
        }
    }

    /// A scanned barcode shows the item you already have, prefills a matched product,
    /// or offers Enter Manually and Search when nothing matches.
    private func handleScan(_ code: String) {
        if let existing = PantryItem.matching(barcode: code, in: session.activePantry) {
            presentLater { scanResult = existing }
            return
        }
        Task { @MainActor in
            isLookingUp = true
            let product = try? await lookup.lookup(barcode: code)
            isLookingUp = false
            presentLater {
                if let product {
                    editorRoute = EditorRoute(mode: .new(barcode: code, product: product))
                } else {
                    addChoices = AddChoices(barcode: code)
                }
            }
        }
    }

    /// Waits for the scanner sheet to finish closing before presenting the next thing.
    private func presentLater(_ action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            action()
        }
    }
}

private enum PantryNameAlert: Identifiable {
    case new, rename
    var id: Self { self }
    var title: String { self == .new ? String(localized: "New Pantry") : String(localized: "Rename Pantry") }
    var confirmTitle: String { self == .new ? String(localized: "Create") : String(localized: "Save") }
}

/// The items of one pantry, grouped by category.
private struct PantryItemsList: View {
    let searchText: String
    let showLowOnly: Bool
    let category: ItemCategory?
    @Binding var path: [PantryItem]
    @Environment(\.managedObjectContext) private var context
    @FetchRequest private var items: FetchedResults<PantryItem>

    init(pantry: Pantry, searchText: String, showLowOnly: Bool, category: ItemCategory?, path: Binding<[PantryItem]>) {
        _path = path
        self.searchText = searchText
        self.showLowOnly = showLowOnly
        self.category = category
        _items = FetchRequest(
            sortDescriptors: [NSSortDescriptor(key: "name", ascending: true, selector: #selector(NSString.localizedCaseInsensitiveCompare(_:)))],
            predicate: NSPredicate(format: "pantry == %@", pantry),
            animation: .default
        )
    }

    var body: some View {
        List {
            if items.isEmpty {
                ContentUnavailableView(
                    "This pantry is empty",
                    systemImage: "cabinet",
                    description: Text("Tap + to scan a barcode or add your first item.")
                )
            } else if filteredItems.isEmpty && category != nil && searchText.isEmpty {
                ContentUnavailableView(
                    "No \(category!.label)",
                    systemImage: category!.symbol,
                    description: Text(showLowOnly ? "Nothing in this category is running low." : "Nothing in this pantry is in this category yet.")
                )
            } else if filteredItems.isEmpty && showLowOnly && searchText.isEmpty {
                ContentUnavailableView("Nothing is running low", systemImage: "checkmark.circle")
            } else if filteredItems.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
            ForEach(groupedCategories, id: \.self) { category in
                Section(category.label) {
                    ForEach(items(in: category)) { item in
                        // A button instead of a NavigationLink, so rows have no disclosure chevron.
                        Button { path.append(item) } label: {
                            PantryItemRow(item: item)
                                .contentShape(Rectangle())
                        }
                        .foregroundStyle(.primary)
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button { item.setLevel(item.quantity.lower); save() } label: {
                                Label("Used Some", systemImage: "minus.circle")
                            }
                            .tint(.orange)
                            .disabled(item.quantity == .empty)
                            Button { item.restock(); save() } label: {
                                Label("Restock", systemImage: "arrow.counterclockwise.circle")
                            }
                            .tint(.green)
                        }
                        .contextMenu {
                            QuantityMenuItems(item: item)
                        }
                    }
                    .onDelete { offsets in delete(offsets, in: category) }
                }
            }
        }
    }

    private var filteredItems: [PantryItem] {
        items.filter { item in
            (!showLowOnly || item.isRunningLow) &&
            (category == nil || item.category == category) &&
            (searchText.isEmpty
             || item.name.localizedCaseInsensitiveContains(searchText)
             || item.barcode == searchText)
        }
    }

    private var groupedCategories: [ItemCategory] {
        let present = Set(filteredItems.map(\.category))
        return ItemCategory.sorted.filter(present.contains)
    }

    private func items(in category: ItemCategory) -> [PantryItem] {
        filteredItems.filter { $0.category == category }
    }

    private func delete(_ offsets: IndexSet, in category: ItemCategory) {
        let sectionItems = items(in: category)
        for index in offsets { context.delete(sectionItems[index]) }
        save()
    }

    private func save() { try? context.save() }
}

private struct AddChoices: Identifiable {
    let id = UUID()
    let barcode: String?
}

private struct SearchRoute: Identifiable {
    let id = UUID()
    let barcode: String?
}

private struct EditorRoute: Identifiable {
    let id = UUID()
    let mode: ItemEditorView.Mode
}

struct PantryItemRow: View {
    @ObservedObject var item: PantryItem
    @AppStorage(QuantityDisplay.storageKey) private var display: QuantityDisplay = .level

    var body: some View {
        HStack(spacing: 10) {
            ItemThumbnail(photoData: item.photoData, category: item.category)
                .frame(width: 40, height: 40)
            // The name takes all the width the amount controls don't need.
            Text(item.name)
                .foregroundStyle(isOut ? Color.red : Color.primary)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            if item.expiration.needsAttention {
                Image(systemName: item.expiration == .expired ? "exclamationmark.triangle.fill" : "clock.fill")
                    .foregroundStyle(item.expiration == .expired ? .red : .orange)
                    .accessibilityLabel(item.expiration.label ?? "")
            }
            if item.count > 1 {
                Text("×\(item.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(item.count) on hand")
                    .fixedSize()
            }
            // Tapping the amount opens a level picker without leaving the list.
            Menu {
                QuantityMenuItems(item: item)
            } label: {
                amount
                    .frame(minWidth: 30, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .accessibilityLabel("\(item.name), \(item.quantity.label) left")
            .accessibilityHint("Change how much is left")
        }
    }

    /// Nothing left: shown in red.
    private var isOut: Bool { item.quantity == .empty }

    @ViewBuilder
    private var amount: some View {
        switch display {
        case .level:
            QuantityGauge(level: item.quantity, isLow: item.isRunningLow)
        case .fraction:
            Text(item.quantity.label)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(isOut ? Color.red : item.isRunningLow ? Color.orange : Color.secondary)
        }
    }
}

/// The five levels as menu buttons, with the current one checked.
struct QuantityMenuItems: View {
    let item: PantryItem

    var body: some View {
        Section("How much is left?") {
            ForEach(QuantityLevel.allCases) { level in
                Button {
                    item.setLevel(level)
                    try? item.managedObjectContext?.save()
                } label: {
                    if level == item.quantity {
                        Label(level.label, systemImage: "checkmark")
                    } else {
                        Text(level.label)
                    }
                }
            }
        }
    }
}

struct ItemThumbnail: View {
    let photoData: Data?
    let category: ItemCategory
    var cornerRadius: CGFloat = 8

    var body: some View {
        // The shape sets the size; the photo fills it and is clipped, so it never spills outside.
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(.quaternary)
            .overlay {
                if let photoData, let image = UIImage(data: photoData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: category.symbol)
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

/// How full an item is, using the system capacity gauge.
struct QuantityGauge: View {
    let level: QuantityLevel
    var isLow: Bool

    var body: some View {
        Gauge(value: level.fraction) {
            EmptyView()
        }
        .gaugeStyle(ThickRingGaugeStyle(tint: level == .empty ? .red : isLow ? .orange : .accentColor))
        .frame(width: 26, height: 26)
        .accessibilityLabel("Quantity \(level.label)")
    }
}

/// Shown after scanning something that is already in the pantry.
struct AlreadyHaveItView: View {
    @ObservedObject var item: PantryItem
    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var context

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        ItemThumbnail(photoData: item.photoData, category: item.category, cornerRadius: 10)
                            .frame(width: 64, height: 64)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name)
                                .font(.headline)
                            Label(item.category.label, systemImage: item.category.symbol)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                } footer: {
                    Text((item.isRunningLow
                          ? String(localized: "This is running low, so it's worth picking up.")
                          : String(localized: "You don't need to buy this yet."))
                         + (item.expiration.label.map { " \($0)." } ?? ""))
                }

                Section("How much is left?") {
                    Picker("How much is left?", selection: $item.quantity) {
                        ForEach(QuantityLevel.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    Stepper(value: $item.count, in: 1...99) {
                        LabeledContent("On Hand", value: "\(item.count)")
                    }
                }

                Section {
                    NavigationLink("Edit Details") {
                        ItemEditorView(mode: .edit(item))
                    }
                }
            }
            .onDisappear { try? context.save() }
            .navigationTitle("Already in Your Pantry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
