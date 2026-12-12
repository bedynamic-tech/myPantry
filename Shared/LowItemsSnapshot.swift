import Foundation

/// What the widgets show: the current pantry's items that are running low.
/// The app writes this to the shared App Group folder whenever the pantry changes,
/// so the widget never has to open the iCloud-synced database itself.
struct LowItemsSnapshot: Codable, Sendable {
    struct Item: Codable, Sendable, Identifiable, Hashable {
        var id: String
        var name: String
        /// Fraction left, 0 to 1.
        var fraction: Double
        var levelLabel: String
        var count: Int
    }

    var pantryName: String
    var items: [Item]
    var totalItems: Int
    var updated: Date

    static let appGroup = "group.tech.mcclain.myPantry"
    static let deepLink = URL(string: "mypantry://low")!

    static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appending(path: "low-items.json")
    }

    static func load() -> LowItemsSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LowItemsSnapshot.self, from: data)
    }

    func save() {
        guard let url = Self.fileURL, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static let preview = LowItemsSnapshot(
        pantryName: "My Pantry",
        items: [
            Item(id: "1", name: "Coffee Creamer", fraction: 0, levelLabel: "Empty", count: 1),
            Item(id: "2", name: "Ground Cumin", fraction: 0.25, levelLabel: "1/4", count: 1),
            Item(id: "3", name: "Jasmine Rice", fraction: 0.25, levelLabel: "1/4", count: 1),
            Item(id: "4", name: "All-Purpose Flour", fraction: 0, levelLabel: "Empty", count: 1),
        ],
        totalItems: 12,
        updated: .now
    )
}
