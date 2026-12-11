import Foundation

/// The main lines of a US Nutrition Facts label. Every value is optional because labels and
/// text recognition both vary. Stored on the item as JSON so it syncs with CloudKit.
struct NutritionFacts: Codable, Equatable, Sendable {
    var servingSize: String?
    var servingsPerContainer: Double?
    var calories: Double?
    var totalFat: Double?          // g
    var saturatedFat: Double?      // g
    var transFat: Double?          // g
    var cholesterol: Double?       // mg
    var sodium: Double?            // mg
    var totalCarbohydrate: Double? // g
    var dietaryFiber: Double?      // g
    var totalSugars: Double?       // g
    var addedSugars: Double?       // g
    var protein: Double?           // g

    var isEmpty: Bool { self == NutritionFacts() }

    /// The numeric lines in label order, for display and editing.
    nonisolated(unsafe) static let fields: [(label: String, unit: String, keyPath: WritableKeyPath<NutritionFacts, Double?>)] = [
        ("Calories", "", \.calories),
        ("Total Fat", "g", \.totalFat),
        ("Saturated Fat", "g", \.saturatedFat),
        ("Trans Fat", "g", \.transFat),
        ("Cholesterol", "mg", \.cholesterol),
        ("Sodium", "mg", \.sodium),
        ("Total Carbohydrate", "g", \.totalCarbohydrate),
        ("Dietary Fiber", "g", \.dietaryFiber),
        ("Total Sugars", "g", \.totalSugars),
        ("Added Sugars", "g", \.addedSugars),
        ("Protein", "g", \.protein),
    ]

    static func format(_ value: Double, unit: String) -> String {
        let number = value.formatted(.number.precision(.fractionLength(0...1)))
        return unit.isEmpty ? number : "\(number) \(unit)"
    }
}

// MARK: - Reading recognized label text

extension NutritionFacts {
    /// Pulls values out of text recognized from a label photo.
    static func parse(_ rawText: String) -> NutritionFacts {
        // Normalize: one line per recognized row, common OCR slips fixed, lowercase for matching.
        let text = rawText
            .replacingOccurrences(of: "\r", with: "\n")
            .lowercased()
            .replacingOccurrences(of: "carbohydrates", with: "carbohydrate")
            .replacingOccurrences(of: "carbs", with: "carbohydrate")

        var facts = NutritionFacts()
        facts.servingSize = servingSize(in: rawText)
        facts.servingsPerContainer = firstNumber(in: text, patterns: [
            #"([0-9]+(?:\.[0-9]+)?)\s*servings?\s*per\s*container"#,
            #"servings?\s*per\s*container\s*(?:about\s*)?([0-9]+(?:\.[0-9]+)?)"#,
        ])
        facts.calories = firstNumber(in: text, patterns: [
            #"calories(?!\s*from)[^0-9\n]{0,12}\n?\s*([0-9]{1,4})"#,
        ])
        facts.totalFat = grams(in: text, label: #"total\s*fat"#)
        facts.saturatedFat = grams(in: text, label: #"saturated\s*fat"#)
        facts.transFat = grams(in: text, label: #"trans\s*fat"#)
        facts.cholesterol = milligrams(in: text, label: #"cholesterol"#)
        facts.sodium = milligrams(in: text, label: #"sodium"#)
        facts.totalCarbohydrate = grams(in: text, label: #"total\s*carbohydrate"#)
        facts.dietaryFiber = grams(in: text, label: #"(?:dietary\s*)?fiber"#)
        facts.totalSugars = grams(in: text, label: #"(?:total\s*)?sugars"#)
        facts.addedSugars = firstNumber(in: text, patterns: [
            #"includes\s*([0-9]+(?:\.[0-9]+)?)\s*g\s*added\s*sugars"#,
            #"added\s*sugars\s*([0-9]+(?:\.[0-9]+)?)\s*g"#,
        ])
        facts.protein = grams(in: text, label: #"protein"#)
        return facts
    }

    private static func grams(in text: String, label: String) -> Double? {
        firstNumber(in: text, patterns: [label + #"[^0-9\n]{0,6}(less\s*than\s*|<\s*)?([0-9]+(?:\.[0-9]+)?)\s*g\b"#,
                                          label + #"[^0-9\n]{0,6}([0-9]+(?:\.[0-9]+)?)"#])
    }

    private static func milligrams(in text: String, label: String) -> Double? {
        firstNumber(in: text, patterns: [label + #"[^0-9\n]{0,6}(less\s*than\s*|<\s*)?([0-9]+(?:\.[0-9]+)?)\s*mg\b"#,
                                          label + #"[^0-9\n]{0,6}([0-9]+(?:\.[0-9]+)?)"#])
    }

    /// The last capture group of the first pattern that matches, as a number.
    private static func firstNumber(in text: String, patterns: [String]) -> Double? {
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            guard let match = regex.firstMatch(in: text, range: range) else { continue }
            for group in stride(from: match.numberOfRanges - 1, through: 1, by: -1) {
                if let r = Range(match.range(at: group), in: text), let value = Double(text[r]) {
                    return value
                }
            }
        }
        return nil
    }

    private static func servingSize(in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)serving\s*size\s*[:\-]?\s*([^\n]+)"#),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range(at: 1), in: text) else { return nil }
        let value = text[r].trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
}
