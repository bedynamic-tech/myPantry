import SwiftUI
import SwiftData

/// How each row on the main list shows the amount left.
enum QuantityDisplay: String, CaseIterable, Identifiable {
    case level
    case fraction

    static let storageKey = "quantityDisplay"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .level: "Level"
        case .fraction: "Fraction"
        }
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(QuantityDisplay.storageKey) private var display: QuantityDisplay = .level
    @Query private var stores: [GroceryStore]

    var body: some View {
        NavigationStack {
            Form {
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
                    NavigationLink {
                        StoresView()
                    } label: {
                        LabeledContent {
                            Text(stores.isEmpty ? "None" : "\(stores.count)")
                        } label: {
                            Label("Stores", systemImage: "storefront")
                        }
                    }
                } header: {
                    Text("Store Reminders")
                } footer: {
                    Text("Get a notification about low items when you arrive at a store you shop at.")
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
        }
    }
}
