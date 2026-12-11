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
                        }
                        .onDelete { offsets in delete(offsets, in: category) }
                    }
                }
            }
            .navigationTitle("Pantry")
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
                        Label("Scan", systemImage: "barcode.viewfinder")
                    }
                    Button { editorRoute = EditorRoute(mode: .new(barcode: nil)) } label: {
                        Label("Add Item", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $isScanning) {
                BarcodeScannerView(onScan: handleScan)
            }
            .sheet(item: $editorRoute) { route in
                NavigationStack { ItemEditorView(mode: route.mode) }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(item: $scanResult) { item in
                AlreadyHaveItView(item: item)
                    .presentationDetents([.medium])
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

    /// A scanned barcode either shows the item we already have, or starts adding a new one.
    private func handleScan(_ code: String) {
        // Let the scanner sheet finish dismissing before presenting the next one.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            if let existing = PantryItem.matching(barcode: code, in: context) {
                scanResult = existing
            } else {
                editorRoute = EditorRoute(mode: .new(barcode: code))
            }
        }
    }
}

private struct EditorRoute: Identifiable {
    let id = UUID()
    let mode: ItemEditorView.Mode
}

struct PantryItemRow: View {
    let item: PantryItem
    @AppStorage(QuantityDisplay.storageKey) private var display: QuantityDisplay = .level

    var body: some View {
        HStack(spacing: 12) {
            ItemThumbnail(photoData: item.photoData, category: item.category)
                .frame(width: 44, height: 44)
            Text(item.name)
            Spacer()
            switch display {
            case .level:
                QuantityGauge(level: item.quantity, isLow: item.isRunningLow)
                    .frame(width: 14, height: 32)
            case .fraction:
                Text(item.quantity.label)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(item.isRunningLow ? .orange : .secondary)
            }
        }
        .accessibilityElement(children: .combine)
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

/// A small vertical "jar" showing how full an item is.
struct QuantityGauge: View {
    let level: QuantityLevel
    var isLow: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Capsule().stroke(.secondary.opacity(0.5), lineWidth: 1)
                Capsule()
                    .fill(isLow ? Color.orange : Color.accentColor)
                    .frame(height: geo.size.height * level.fraction)
            }
        }
        .accessibilityLabel("Quantity \(level.label)")
    }
}

/// Shown after scanning something that is already in the pantry.
struct AlreadyHaveItView: View {
    @Bindable var item: PantryItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Label("You already have this", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(.green)
            ItemThumbnail(photoData: item.photoData, category: item.category)
                .frame(width: 96, height: 96)
            Text(item.name).font(.title3.bold())
            QuantityPicker(selection: $item.quantity)
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}
