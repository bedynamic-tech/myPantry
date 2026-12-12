import SwiftUI

/// First step of adding an item by hand: search Open Food Facts, or skip to typing it in.
struct ProductSearchView: View {
    /// A scanned barcode with no match. It is kept on whatever item gets added.
    var barcode: String?
    var lookup: any ProductLookup = OpenFoodFactsLookup()

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [ProductInfo] = []
    @State private var state: SearchState = .idle
    @State private var path: [Route] = []

    enum SearchState: Equatable { case idle, searching, done, failed }

    enum Route: Hashable {
        case manual(name: String)
        case product(ProductInfo)
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Button { path.append(.manual(name: trimmedQuery)) } label: {
                        Label(trimmedQuery.isEmpty ? "Enter Item Manually" : "Add \"\(trimmedQuery)\" Manually",
                              systemImage: "square.and.pencil")
                    }
                }

                if !results.isEmpty {
                    Section {
                        ForEach(results, id: \.barcode) { product in
                            Button { path.append(.product(product)) } label: {
                                ProductResultRow(product: product)
                                    .contentShape(Rectangle())
                            }
                            .foregroundStyle(.primary)
                        }
                    } header: {
                        Text("Products")
                    } footer: {
                        Text("Results from Open Food Facts.")
                    }
                }
            }
            .overlay { overlay }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search products")
            .task(id: query) { await debouncedSearch() }
            .navigationTitle("Add Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .manual(let name):
                    ItemEditorView(mode: .new(barcode: barcode, product: name.isEmpty ? nil : manualProduct(name)), onFinish: { dismiss() })
                case .product(let product):
                    ItemEditorView(mode: .new(barcode: barcode, product: product), onFinish: { dismiss() })
                }
            }
        }
    }

    @ViewBuilder
    private var overlay: some View {
        switch state {
        case .searching where results.isEmpty:
            ProgressView()
        case .done where results.isEmpty:
            ContentUnavailableView("No products found", systemImage: "magnifyingglass",
                                   description: Text("Add it manually instead."))
        case .failed:
            ContentUnavailableView("Search is unavailable", systemImage: "wifi.exclamationmark",
                                   description: Text("Check your connection, or add the item manually."))
        case .idle where trimmedQuery.isEmpty:
            ContentUnavailableView("Search for a product", systemImage: "magnifyingglass",
                                   description: Text("Type a name or brand, like \"cumin\" or \"Barilla\"."))
        default:
            EmptyView()
        }
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }

    /// Waits for typing to pause before searching. Open Food Facts limits searches to 10 a minute.
    private func debouncedSearch() async {
        let text = trimmedQuery
        guard text.count >= 2 else {
            results = []
            state = .idle
            return
        }
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled else { return }
        state = .searching
        do {
            let found = try await lookup.search(text)
            guard !Task.isCancelled else { return }
            results = found
            state = .done
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            state = .failed
        }
    }

    /// A name-only "product" so the editor starts with the typed name filled in.
    private func manualProduct(_ name: String) -> ProductInfo {
        ProductInfo(barcode: "", name: name, brand: nil, size: nil, imageURL: nil,
                    suggestedCategory: OpenFoodFactsLookup.category(from: [name]))
    }
}

private struct ProductResultRow: View {
    let product: ProductInfo

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: product.imageURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: product.suggestedCategory.symbol).foregroundStyle(.secondary)
            }
            .frame(width: 44, height: 44)
            .background(.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(product.displayName).lineLimit(2)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }

    private var detail: String? {
        let parts = [product.size].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
