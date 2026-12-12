import SwiftUI
import CoreData
import PhotosUI

/// Adds a new item or edits an existing one.
struct ItemEditorView: View {
    enum Mode {
        case new(barcode: String? = nil, product: ProductInfo? = nil)
        case edit(PantryItem)
    }

    let mode: Mode
    var lookup: any ProductLookup = OpenFoodFactsLookup()
    /// Set when the editor is pushed inside another flow; called after Save instead of dismissing.
    var onFinish: (() -> Void)?

    @Environment(\.managedObjectContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(PantrySession.self) private var session

    @State private var name = ""
    @State private var category: ItemCategory = .other
    @State private var quantity: QuantityLevel = .full
    @State private var lowThreshold: QuantityLevel = .quarter
    @State private var count = 1
    @State private var usualBuy = 1
    @State private var remindAtStores = true
    @State private var selectedStoreIDs: Set<NSManagedObjectID> = []
    @State private var barcode = ""
    @State private var notes = ""
    @State private var hasExpiration = false
    @State private var showExpirationPrompt = false
    /// Save once the Best By prompt has finished closing.
    @State private var saveAfterPrompt = false
    @State private var expiresAt = Calendar.current.date(byAdding: .month, value: 1, to: .now) ?? .now
    @State private var photoData: Data?
    @State private var didLoad = false

    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var confirmDelete = false
    @State private var showScanner = false
    @State private var lookupState: LookupState = .idle

    enum LookupState: Equatable {
        case idle, loading, found(String), notFound, failed
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    ItemThumbnail(photoData: photoData, category: category, cornerRadius: 16)
                        .frame(width: 160, height: 160)
                    Menu {
                        if CameraPicker.isAvailable {
                            Button { showCamera = true } label: {
                                Label("Take Photo", systemImage: "camera")
                            }
                        }
                        Button { showLibrary = true } label: {
                            Label("Choose from Library", systemImage: "photo.on.rectangle")
                        }
                        if photoData != nil {
                            Button(role: .destructive) { photoData = nil } label: {
                                Label("Remove Photo", systemImage: "trash")
                            }
                        }
                    } label: {
                        Text(photoData == nil ? "Add Photo" : "Change Photo")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section("Item") {
                TextField("Name", text: $name)
                Picker("Category", selection: $category) {
                    ForEach(ItemCategory.sorted) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
            }

            Section {
                // Emptying one of several opens the next: one fewer on hand, back to Full.
                QuantityPicker(selection: Binding(
                    get: { quantity },
                    set: { level in
                        if level == .empty && count > 1 {
                            withAnimation {
                                count -= 1
                                quantity = .full
                            }
                        } else {
                            quantity = level
                        }
                    }
                ))
                Stepper(value: $count, in: 1...99) {
                    LabeledContent("On Hand", value: "\(count)")
                }
                Stepper(value: $usualBuy, in: 1...99) {
                    LabeledContent("Usually Buy", value: "\(usualBuy)")
                }
            } header: {
                Text("How much is left?")
            }

            Section {
                Toggle("Expiration Date", isOn: $hasExpiration.animation())
                if hasExpiration {
                    DatePicker("Best By", selection: $expiresAt, displayedComponents: .date)
                }
            } header: {
                Text(category.suggestsExpiration && !hasExpiration ? "Expiration (Recommended)" : "Expiration")
            } footer: {
                if hasExpiration {
                    Text(ExpirationReminder.daysBefore == 0
                         ? "You'll get a reminder the day it expires."
                         : "You'll get a reminder \(ExpirationReminder.describe(ExpirationReminder.daysBefore).lowercased()) it expires.")
                } else if category.suggestsExpiration {
                    Text("\(category.label) items usually expire. Add a date and myPantry will remind you before it goes bad.")
                }
            }

            Section {
                Picker("Low at", selection: $lowThreshold) {
                    ForEach(QuantityLevel.lowThresholdChoices) { Text($0.label).tag($0) }
                }
                Toggle("Remind me at stores", isOn: $remindAtStores)
                if remindAtStores && !allStores.isEmpty {
                    NavigationLink {
                        ItemStoresPicker(stores: allStores, selection: $selectedStoreIDs)
                    } label: {
                        LabeledContent("Stores", value: storeSummary)
                    }
                }
            } header: {
                Text("Running Low")
            } footer: {
                Text(lowThreshold == .empty
                     ? "Counts as low only when it is empty."
                     : "Counts as low at \(lowThreshold.label) or less.")
            }

            Section {
                HStack {
                    TextField("Barcode", text: $barcode)
                        .keyboardType(.numberPad)
                    Button { showScanner = true } label: {
                        Image(systemName: "barcode.viewfinder")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Scan barcode")
                }
                if !barcode.isEmpty {
                    Button("Look Up Product") { Task { await lookUp(barcode) } }
                        .disabled(lookupState == .loading)
                }
                lookupStatus
            } header: {
                Text("Barcode")
            } footer: {
                Text("Product details come from Open Food Facts, a free community database.")
            }

            Section("Notes") {
                TextField("Optional", text: $notes, axis: .vertical)
            }

            if case .edit = mode {
                Section {
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Text("Remove Item")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .navigationTitle(isNew ? "New Item" : "Edit Item")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isNew && onFinish == nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: saveTapped)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .sheet(isPresented: $showExpirationPrompt, onDismiss: {
            if saveAfterPrompt { save() }
        }) {
            NavigationStack {
                Form {
                    Section {
                        DatePicker("Best By", selection: $expiresAt, in: Date.now..., displayedComponents: .date)
                            .datePickerStyle(.graphical)
                    } footer: {
                        Text("\(category.label) items usually expire. myPantry will remind you \(ExpirationReminder.describe(ExpirationReminder.daysBefore).lowercased()).")
                    }
                }
                .navigationTitle("Add a Best By Date?")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Skip") {
                            saveAfterPrompt = true
                            showExpirationPrompt = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add Date") {
                            hasExpiration = true
                            saveAfterPrompt = true
                            showExpirationPrompt = false
                        }
                    }
                }
            }
            .presentationDetents([.large])
        }
        .confirmationDialog("Remove \(name.isEmpty ? "this item" : name) from your pantry?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Remove Item", role: .destructive, action: deleteItem)
        }
        .photosPicker(isPresented: $showLibrary, selection: $photoItem, matching: .images)
        .sheet(isPresented: $showCamera) {
            CameraPicker { image in photoData = image.pantryJPEGData() }
                .ignoresSafeArea()
        }
        .sheet(isPresented: $showScanner) {
            BarcodeScannerView { code in
                barcode = code
                Task { await lookUp(code) }
            }
        }
        .onChange(of: photoItem) { _, newItem in
            Task {
                guard let data = try? await newItem?.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { return }
                photoData = image.pantryJPEGData()
            }
        }
        .task { await loadInitialState() }
    }

    @ViewBuilder
    private var lookupStatus: some View {
        switch lookupState {
        case .idle:
            EmptyView()
        case .loading:
            HStack { ProgressView(); Text("Looking up product...").foregroundStyle(.secondary) }
        case .found(let productName):
            Label("Matched \(productName)", systemImage: "checkmark.circle")
                .foregroundStyle(.green)
        case .notFound:
            Label("No match found. Fill in the details yourself.", systemImage: "questionmark.circle")
                .foregroundStyle(.secondary)
        case .failed:
            Label("Could not reach the product database.", systemImage: "wifi.exclamationmark")
                .foregroundStyle(.orange)
        }
    }

    private var isNew: Bool {
        if case .new = mode { return true }
        return false
    }

    private func loadInitialState() async {
        guard !didLoad else { return }
        didLoad = true
        switch mode {
        case .new(let scanned, let product):
            if let product {
                barcode = scanned ?? product.barcode
                apply(product)
                if !product.barcode.isEmpty { lookupState = .found(product.displayName) }
                await loadPhoto(from: product)
            } else if let scanned, !scanned.isEmpty {
                barcode = scanned
                await lookUp(scanned)
            }
        case .edit(let item):
            name = item.name
            category = item.category
            quantity = item.quantity
            lowThreshold = item.lowThreshold
            count = Int(item.count)
            usualBuy = Int(item.usualBuy)
            remindAtStores = item.remindAtStores
            selectedStoreIDs = Set(item.stores.map(\.objectID))
            barcode = item.barcode ?? ""
            notes = item.notes
            photoData = item.photoData
            if let date = item.expiresAt {
                hasExpiration = true
                expiresAt = date
            }
        }
    }

    /// Fills in empty fields from the product database. Never overwrites what the user typed.
    private func lookUp(_ code: String) async {
        lookupState = .loading
        do {
            guard let product = try await lookup.lookup(barcode: code) else {
                lookupState = .notFound
                return
            }
            apply(product)
            lookupState = .found(product.displayName)
            await loadPhoto(from: product)
        } catch {
            lookupState = .failed
        }
    }

    /// The pantry this item belongs to, or will be added to.
    private var pantry: Pantry {
        if case .edit(let item) = mode, let pantry = item.pantry { return pantry }
        return session.activePantry
    }

    private var allStores: [GroceryStore] { pantry.sortedStores }

    private var chosenStores: [GroceryStore] {
        allStores.filter { selectedStoreIDs.contains($0.objectID) }
    }

    private var storeSummary: String {
        let names = chosenStores.map(\.name)
        switch names.count {
        case 0: return "Any Store"
        case 1: return names[0]
        default: return "\(names.count) Stores"
        }
    }

    private func deleteItem() {
        guard case .edit(let item) = mode else { return }
        dismiss()
        ExpirationReminder.cancel(for: item)
        context.delete(item)
        try? context.save()
    }

    /// Fills empty fields from a product. Never overwrites what the user typed.
    private func apply(_ product: ProductInfo) {
        if name.isEmpty { name = product.displayName }
        if category == .other { category = product.suggestedCategory }
        if notes.isEmpty, let size = product.size { notes = size }
    }

    private func loadPhoto(from product: ProductInfo) async {
        guard photoData == nil, let url = product.imageURL,
              let data = await ImageDownloader.data(from: url),
              let image = UIImage(data: data) else { return }
        photoData = image.pantryJPEGData()
    }

    /// New perishable items without a date get one chance to add it before saving.
    private func saveTapped() {
        if isNew && category.suggestsExpiration && !hasExpiration {
            showExpirationPrompt = true
        } else {
            save()
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let trimmedBarcode = barcode.trimmingCharacters(in: .whitespaces)
        var savedItem: PantryItem?
        switch mode {
        case .new:
            let item = PantryItem(
                context: context,
                name: trimmedName,
                category: category,
                quantity: quantity,
                barcode: trimmedBarcode.isEmpty ? nil : trimmedBarcode,
                notes: notes,
                photoData: photoData,
                lowThreshold: lowThreshold,
                remindAtStores: remindAtStores,
                pantry: pantry
            )
            item.count = Int64(count)
            item.usualBuy = Int64(usualBuy)
            item.stores = Set(chosenStores)
            savedItem = item
        case .edit(let item):
            item.name = trimmedName
            item.category = category
            item.quantity = quantity
            item.barcode = trimmedBarcode.isEmpty ? nil : trimmedBarcode
            item.notes = notes
            item.photoData = photoData
            item.lowThreshold = lowThreshold
            item.count = Int64(count)
            item.usualBuy = Int64(usualBuy)
            item.remindAtStores = remindAtStores
            item.stores = Set(chosenStores)
            item.updatedAt = .now
            savedItem = item
        }
        savedItem?.expiresAt = hasExpiration ? expiresAt : nil
        try? context.save()
        if let savedItem {
            Task { await ExpirationReminder.update(for: savedItem) }
        }
        if let onFinish { onFinish() } else { dismiss() }
    }
}

/// Choose which saved stores an item reminds at. No selection means any store.
struct ItemStoresPicker: View {
    let stores: [GroceryStore]
    @Binding var selection: Set<NSManagedObjectID>

    var body: some View {
        List {
            Section {
                Button {
                    selection.removeAll()
                } label: {
                    checkRow("Any Store", isOn: selection.isEmpty)
                }
            } footer: {
                Text("Reminds you at every saved store.")
            }
            Section {
                ForEach(stores) { store in
                    Button {
                        let id = store.objectID
                        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
                    } label: {
                        checkRow(store.name, subtitle: store.address, isOn: selection.contains(store.objectID))
                    }
                }
            } header: {
                Text("Only These Stores")
            } footer: {
                Text("Reminds you only when you arrive at the stores you pick.")
            }
        }
        .navigationTitle("Stores")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func checkRow(_ title: String, subtitle: String = "", isOn: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if isOn {
                Image(systemName: "checkmark").foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
    }
}

#Preview("New") {
    NavigationStack { ItemEditorView(mode: .new(barcode: nil)) }
        .environment(PantrySession(persistence: PersistenceController(inMemory: true)))
}
