import Foundation

enum ItemCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case spices
    case pastaAndNoodles
    case grainsAndRice
    case baking
    case cannedGoods
    case condiments
    case snacks
    case beverages
    case produce
    case dairy
    case bread
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .spices: String(localized: "Spices & Seasonings")
        case .pastaAndNoodles: String(localized: "Pasta & Noodles")
        case .grainsAndRice: String(localized: "Grains & Rice")
        case .baking: String(localized: "Baking")
        case .cannedGoods: String(localized: "Canned Goods")
        case .condiments: String(localized: "Condiments & Sauces")
        case .snacks: String(localized: "Snacks")
        case .beverages: String(localized: "Beverages")
        case .produce: String(localized: "Fruits & Vegetables")
        case .dairy: String(localized: "Dairy & Refrigerated")
        case .bread: String(localized: "Bread & Bakery")
        case .other: String(localized: "Other")
        }
    }

    var symbol: String {
        switch self {
        case .spices: "leaf"
        case .pastaAndNoodles: "fork.knife"
        case .grainsAndRice: "takeoutbag.and.cup.and.straw"
        case .baking: "birthday.cake"
        case .cannedGoods: "cylinder"
        case .condiments: "drop"
        case .snacks: "popcorn"
        case .beverages: "cup.and.saucer"
        case .produce: "carrot"
        case .dairy: "refrigerator"
        case .bread: "basket"
        case .other: "shippingbox"
        }
    }

    /// Whether items like this usually have an expiration date worth tracking.
    /// Spices, dry pasta and grains keep for a long time, so the app doesn't nag about them.
    var suggestsExpiration: Bool {
        switch self {
        case .produce, .dairy, .bread, .condiments, .beverages, .snacks, .baking, .cannedGoods: true
        case .spices, .pastaAndNoodles, .grainsAndRice, .other: false
        }
    }

    /// Display order: alphabetical by name, with Other last.
    static var sorted: [ItemCategory] {
        allCases.filter { $0 != .other }.sorted { $0.label.localizedCompare($1.label) == .orderedAscending } + [.other]
    }
}
