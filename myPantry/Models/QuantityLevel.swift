import Foundation

/// How much of an item is left. Kept coarse on purpose so updating it takes one tap.
enum QuantityLevel: String, CaseIterable, Identifiable, Codable, Sendable {
    case full
    case threeQuarters
    case half
    case quarter
    case empty

    var id: String { rawValue }

    var label: String {
        switch self {
        case .full: String(localized: "Full")
        case .threeQuarters: String(localized: "3/4")
        case .half: String(localized: "1/2")
        case .quarter: String(localized: "1/4")
        case .empty: String(localized: "Empty")
        }
    }

    /// Fraction remaining, from 0 to 1. Useful for gauges.
    var fraction: Double {
        switch self {
        case .full: 1
        case .threeQuarters: 0.75
        case .half: 0.5
        case .quarter: 0.25
        case .empty: 0
        }
    }

    /// One step less, such as Full to 3/4. Empty stays empty.
    var lower: QuantityLevel {
        let all = Self.allCases
        let index = all.firstIndex(of: self)!
        return all[min(index + 1, all.count - 1)]
    }

    /// Levels that make sense as an item's "low" point.
    static let lowThresholdChoices: [QuantityLevel] = [.threeQuarters, .half, .quarter, .empty]

    /// Whether this level counts as low for an item whose low level is `threshold`.
    func isLow(threshold: QuantityLevel = .quarter) -> Bool {
        fraction <= threshold.fraction
    }
}
