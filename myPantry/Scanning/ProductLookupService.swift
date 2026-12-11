import Foundation

/// What we learned about a barcode from an online product database.
struct ProductInfo: Hashable, Sendable {
    var barcode: String
    var name: String
    var brand: String?
    var size: String?
    var imageURL: URL?
    var suggestedCategory: ItemCategory
    /// Nutrition from Open Food Facts, when the product has it. Search results leave this out.
    var nutrition: NutritionFacts? = nil

    /// Name shown in the pantry, such as "Barilla Spaghetti".
    var displayName: String {
        guard let brand, !brand.isEmpty,
              !name.localizedCaseInsensitiveContains(brand) else { return name }
        return "\(brand) \(name)"
    }
}

protocol ProductLookup: Sendable {
    /// Returns nil when the product is not in the database.
    func lookup(barcode: String) async throws -> ProductInfo?
    /// Finds products whose name or brand matches `query`.
    func search(_ query: String) async throws -> [ProductInfo]
}

/// Looks up barcodes in Open Food Facts (https://world.openfoodfacts.org), a free, open
/// product database. Read requests need no API key, only a descriptive User-Agent.
struct OpenFoodFactsLookup: ProductLookup {
    var session: URLSession = .shared
    var baseURL = URL(string: "https://world.openfoodfacts.org")!
    /// Search-a-licious, Open Food Facts' full-text search service.
    var searchURL = URL(string: "https://search.openfoodfacts.org/search")!

    static let userAgent = "myPantry-iOS/0.1 (personal pantry tracker)"

    func lookup(barcode: String) async throws -> ProductInfo? {
        let code = barcode.filter(\.isNumber)
        guard !code.isEmpty else { return nil }

        var components = URLComponents(
            url: baseURL.appending(path: "api/v2/product/\(code).json"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "fields", value: "product_name,brands,quantity,image_front_url,image_url,categories_tags,serving_size,nutriments")
        ]

        var request = URLRequest(url: components.url!)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode == 404 { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try Self.parse(data, barcode: code)
    }

    func search(_ query: String) async throws -> [ProductInfo] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else { return [] }
        var components = URLComponents(url: searchURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "page_size", value: "25"),
            URLQueryItem(name: "fields", value: "code,product_name,brands,quantity,image_front_url,categories_tags"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try Self.parseSearch(data)
    }

    static func parseSearch(_ data: Data) throws -> [ProductInfo] {
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        var seen = Set<String>()
        return (decoded.hits ?? []).compactMap { hit in
            guard let code = hit.code, let name = hit.product_name?.trimmingCharacters(in: .whitespaces),
                  !name.isEmpty, seen.insert(code).inserted else { return nil }
            let brand = hit.brands?.first.map(cleanTag)
            return ProductInfo(
                barcode: code,
                name: name,
                brand: brand,
                size: hit.quantity,
                imageURL: hit.image_front_url.flatMap(URL.init(string:)),
                suggestedCategory: category(from: [name] + (hit.categories_tags ?? []))
            )
        }
    }

    /// Turns a tag like "xx:simply-organic" into "Simply Organic".
    static func cleanTag(_ tag: String) -> String {
        var value = tag
        if let colon = value.firstIndex(of: ":"), value.distance(from: value.startIndex, to: colon) == 2 {
            value = String(value[value.index(after: colon)...])
        }
        value = value.replacingOccurrences(of: "-", with: " ")
        return value == value.lowercased() ? value.capitalized : value
    }

    static func parse(_ data: Data, barcode: String) throws -> ProductInfo? {
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        guard decoded.status == 1, let product = decoded.product,
              let name = product.product_name?.trimmingCharacters(in: .whitespaces),
              !name.isEmpty else { return nil }

        let brand = product.brands?
            .split(separator: ",").first
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let image = product.image_front_url ?? product.image_url

        return ProductInfo(
            barcode: barcode,
            name: name,
            brand: brand,
            size: product.quantity,
            imageURL: image.flatMap(URL.init(string:)),
            suggestedCategory: category(from: [name] + (product.categories_tags ?? [])),
            nutrition: nutrition(from: product.nutriments, servingSize: product.serving_size)
        )
    }

    /// Converts Open Food Facts nutriments into label values. Uses per-serving numbers when the
    /// product has them, otherwise per 100 g. Open Food Facts stores sodium and cholesterol in grams.
    static func nutrition(from nutriments: [String: FlexibleNumber]?, servingSize: String?) -> NutritionFacts? {
        guard let nutriments else { return nil }
        let perServing = nutriments["energy-kcal_serving"] != nil || nutriments["proteins_serving"] != nil
        let suffix = perServing ? "_serving" : "_100g"
        func value(_ key: String, scale: Double = 1) -> Double? {
            guard let number = nutriments[key + suffix]?.value else { return nil }
            return (number * scale * 10).rounded() / 10
        }
        var facts = NutritionFacts()
        facts.servingSize = perServing ? servingSize?.trimmingCharacters(in: .whitespaces) : "100 g"
        facts.calories = value("energy-kcal").map { $0.rounded() }
        facts.totalFat = value("fat")
        facts.saturatedFat = value("saturated-fat")
        facts.transFat = value("trans-fat")
        facts.cholesterol = value("cholesterol", scale: 1000).map { $0.rounded() }
        facts.sodium = value("sodium", scale: 1000).map { $0.rounded() }
        facts.totalCarbohydrate = value("carbohydrates")
        facts.dietaryFiber = value("fiber")
        facts.totalSugars = value("sugars")
        facts.addedSugars = value("added-sugars")
        facts.protein = value("proteins")
        // A serving size alone isn't worth saving.
        var numbersOnly = facts
        numbersOnly.servingSize = nil
        return numbersOnly.isEmpty ? nil : facts
    }

    /// Maps Open Food Facts category tags (like "en:spices") onto our categories.
    static func category(from tags: [String]) -> ItemCategory {
        // Open Food Facts lists tags from general to specific, so check the most specific first.
        // Broad parent tags like "plant-based-foods-and-beverages" would otherwise match the wrong rule.
        let ignored: Set<String> = ["plant-based-foods-and-beverages", "plant-based-foods", "foods", "beverages-and-beverages-preparations"]
        for tag in tags.reversed() {
            let value = tag.lowercased()
            let bare = value.split(separator: ":", maxSplits: 1).last.map(String.init) ?? value
            guard !ignored.contains(bare) else { continue }
            if let match = categoryRules.first(where: { $0.keywords.contains(where: bare.contains) }) {
                return match.category
            }
        }
        return .other
    }

    /// Checked in order, so more specific products (juice, sauce, canned) win over plain produce.
    static let categoryRules: [(category: ItemCategory, keywords: [String])] = [
        (.spices, ["spice", "seasoning", "herb", "salt", "pepper", "cumin", "paprika", "cinnamon", "oregano", "basil", "thyme", "turmeric", "chili", "nutmeg", "ginger", "garlic powder", "onion powder"]),
        (.pastaAndNoodles, ["pasta", "noodle", "spaghetti", "macaroni"]),
        (.beverages, ["beverage", "drink", "coffee", "juice", "soda"]),
        (.dairy, ["dairy", "milk", "cheese", "yogurt", "creamer", "butter", "cream"]),
        (.bread, ["bread", "bakery", "bagel", "tortilla", "bun", "baguette"]),
        (.grainsAndRice, ["rice", "grain", "cereal", "oat", "quinoa", "lentil", "bean"]),
        (.baking, ["flour", "sugar", "baking", "yeast", "chocolate-chip"]),
        (.cannedGoods, ["canned", "tinned", "soup"]),
        (.condiments, ["sauce", "condiment", "dressing", "vinegar", "oil", "ketchup", "mustard", "jam", "marmalade", "spread"]),
        (.snacks, ["snack", "chip", "crisp", "cracker", "cookie", "biscuit", "bar"]),
        (.beverages, ["tea"]),
        (.produce, ["fruit", "vegetable", "produce", "orange", "citrus", "apple", "banana", "lemon", "lime", "grape", "berry", "berries", "pear", "peach", "plum", "mango", "melon", "pineapple", "avocado", "cherry", "cherries", "kiwi", "tangerine", "clementine", "mandarin", "carrot", "potato", "onion", "tomato", "lettuce", "spinach", "broccoli", "cucumber", "celery", "zucchini", "squash", "cabbage", "kale", "mushroom", "garlic", "salad"]),
    ]

    private struct SearchResponse: Decodable {
        var hits: [Hit]?
    }

    private struct Hit: Decodable {
        var code: String?
        var product_name: String?
        var brands: [String]?
        var quantity: String?
        var image_front_url: String?
        var categories_tags: [String]?
    }

    private struct Response: Decodable {
        var status: Int?
        var product: Product?
    }

    private struct Product: Decodable {
        var product_name: String?
        var brands: String?
        var quantity: String?
        var image_front_url: String?
        var image_url: String?
        var categories_tags: [String]?
        var serving_size: String?
        var nutriments: [String: FlexibleNumber]?
    }
}

/// Open Food Facts mixes numbers, numeric strings and plain strings in `nutriments`.
struct FlexibleNumber: Decodable, Sendable {
    var value: Double?
    init(_ value: Double?) { self.value = value }
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) { value = number }
        else if let text = try? container.decode(String.self) { value = Double(text) }
        else { value = nil }
    }
}

enum ImageDownloader {
    /// Downloads an image and returns its bytes, or nil on any failure.
    static func data(from url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue(OpenFoodFactsLookup.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
