import SwiftUI
import SwiftData
import PhotosUI

/// Adds a new item or edits an existing one.
struct ItemEditorView: View {
    enum Mode {
        case new(barcode: String?)
        case edit(PantryItem)
    }

    let mode: Mode
    var lookup: any ProductLookup = OpenFoodFactsLookup()

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var category: ItemCategory = .other
    @State private var quantity: QuantityLevel = .full
    @State private var lowThreshold: QuantityLevel = .quarter
    @State private var remindAtStores = true
    @State private var barcode = ""
    @State private var notes = ""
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
                    ForEach(ItemCategory.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
            }

            Section("How much is left?") {
                QuantityPicker(selection: $quantity)
            }

            Section {
                Picker("Low at", selection: $lowThreshold) {
                    ForEach(QuantityLevel.lowThresholdChoices) { Text($0.label).tag($0) }
                }
                Toggle("Remind me at stores", isOn: $remindAtStores)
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
            if isNew {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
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
        case .new(let scanned):
            if let scanned, !scanned.isEmpty {
                barcode = scanned
                await lookUp(scanned)
            }
        case .edit(let item):
            name = item.name
            category = item.category
            quantity = item.quantity
            lowThreshold = item.lowThreshold
            remindAtStores = item.remindAtStores
            barcode = item.barcode ?? ""
            notes = item.notes
            photoData = item.photoData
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
            if name.isEmpty { name = product.displayName }
            if category == .other { category = product.suggestedCategory }
            if notes.isEmpty, let size = product.size { notes = size }
            lookupState = .found(product.displayName)
            if photoData == nil, let url = product.imageURL,
               let data = await ImageDownloader.data(from: url),
               let image = UIImage(data: data) {
                photoData = image.pantryJPEGData()
            }
        } catch {
            lookupState = .failed
        }
    }

    private func deleteItem() {
        guard case .edit(let item) = mode else { return }
        dismiss()
        context.delete(item)
        try? context.save()
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let trimmedBarcode = barcode.trimmingCharacters(in: .whitespaces)
        switch mode {
        case .new:
            let item = PantryItem(
                name: trimmedName,
                category: category,
                quantity: quantity,
                barcode: trimmedBarcode.isEmpty ? nil : trimmedBarcode,
                notes: notes,
                photoData: photoData,
                lowThreshold: lowThreshold,
                remindAtStores: remindAtStores
            )
            context.insert(item)
        case .edit(let item):
            item.name = trimmedName
            item.category = category
            item.quantity = quantity
            item.barcode = trimmedBarcode.isEmpty ? nil : trimmedBarcode
            item.notes = notes
            item.photoData = photoData
            item.lowThreshold = lowThreshold
            item.remindAtStores = remindAtStores
            item.updatedAt = .now
        }
        dismiss()
    }
}

#Preview("New") {
    NavigationStack { ItemEditorView(mode: .new(barcode: nil)) }
        .modelContainer(for: [PantryItem.self, GroceryStore.self], inMemory: true)
}
