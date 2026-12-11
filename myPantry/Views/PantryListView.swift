import SwiftUI
import SwiftData

/// Home screen. Built for the in-store question: "Do I already have this?"
struct PantryListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \PantryItem.name) private var items: [PantryItem]

    @State private var searchText = ""
    @State private var showLowOnly = false
    @State private var isScanning = false
    @State private var editorRoute: EditorRoute?
    @State private var scanResult: PantryItem?
    @State private var showSettings = false
    @State private var searchRoute: SearchRoute?
    @State private var isLookingUp = false
    /// Set when a scan found nothing (or the user had no barcode); shows Enter Manually / Search.
    @State private var addChoices: AddChoices?
    private let lookup: any ProductLookup = OpenFoodFactsLookup()

    var body: some View {
        NavigationStack {
            List {
                if items.isEmpty {
                    ContentUnavailableView(
                        "Your pantry is empty",
                        systemImage: "cabinet",
                        description: Text("Scan a barcode or tap + to add your first item.")
                    )
                } else if filteredItems.isEmpty && showLowOnly && searchText.isEmpty {
                    ContentUnavailableView("Nothing is running low", systemImage: "checkmark.circle")
                } else if filteredItems.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
                ForEach(groupedCategories, id: \.self) { category in
                    Section(category.label) {
                        ForEach(items(in: category)) { item in
                            NavigationLink(value: item) {
                                PantryItemRow(item: item)
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button { item.setLevel(item.quantity.lower) } label: {
                                    Label("Used Some", systemImage: "minus.circle")
                                }
                                .tint(.orange)
                                .disabled(item.quantity == .empty)
                                Button { item.restock() } label: {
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
            .navigationTitle("myPantry")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: PantryItem.self) { item in
                ItemEditorView(mode: .edit(item))
            }
            .searchable(text: $searchText, prompt: "Do I have...?")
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
                    Button { isScanning = true } label: {
                        Label("Add Item", systemImage: "plus")
                    }
                    .disabled(isLookingUp)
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
                    presentLater { addChoices = AddChoices(barcode: nil) }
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

    // MARK: - Data

    private var filteredItems: [PantryItem] {
        items.filter { item in
            (!showLowOnly || item.isRunningLow) &&
            (searchText.isEmpty
             || item.name.localizedCaseInsensitiveContains(searchText)
             || item.barcode == searchText)
        }
    }

    private var groupedCategories: [ItemCategory] {
        let present = Set(filteredItems.map(\.category))
        return ItemCategory.allCases.filter(present.contains)
    }

    private func items(in category: ItemCategory) -> [PantryItem] {
        filteredItems.filter { $0.category == category }
    }

    private func delete(_ offsets: IndexSet, in category: ItemCategory) {
        let sectionItems = items(in: category)
        for index in offsets { context.delete(sectionItems[index]) }
    }

    /// A scanned barcode shows the item you already have, prefills a matched product,
    /// or offers Enter Manually and Search when nothing matches.
    private func handleScan(_ code: String) {
        if let existing = PantryItem.matching(barcode: code, in: context) {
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
    let item: PantryItem
    @AppStorage(QuantityDisplay.storageKey) private var display: QuantityDisplay = .level

    var body: some View {
        HStack(spacing: 10) {
            ItemThumbnail(photoData: item.photoData, category: item.category)
                .frame(width: 40, height: 40)
            // The name takes all the width the amount controls don't need.
            Text(item.name)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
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

    @ViewBuilder
    private var amount: some View {
        switch display {
        case .level:
            QuantityGauge(level: item.quantity, isLow: item.isRunningLow)
        case .fraction:
            Text(item.quantity.label)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(item.isRunningLow ? Color.orange : Color.secondary)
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
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(isLow ? .orange : .accentColor)
        .scaleEffect(0.45)
        .frame(width: 26, height: 26)
        .accessibilityLabel("Quantity \(level.label)")
    }
}

/// Shown after scanning something that is already in the pantry.
struct AlreadyHaveItView: View {
    @Bindable var item: PantryItem
    @Environment(\.dismiss) private var dismiss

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
                    Text(item.isRunningLow
                         ? "This is running low, so it's worth picking up."
                         : "You don't need to buy this yet.")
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
