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
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .spices: "Spices & Seasonings"
        case .pastaAndNoodles: "Pasta & Noodles"
        case .grainsAndRice: "Grains & Rice"
        case .baking: "Baking"
        case .cannedGoods: "Canned Goods"
        case .condiments: "Condiments & Sauces"
        case .snacks: "Snacks"
        case .beverages: "Beverages"
        case .other: "Other"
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
        case .other: "shippingbox"
        }
    }
}
