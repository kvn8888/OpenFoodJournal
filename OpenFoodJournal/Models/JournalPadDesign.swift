// OpenFoodJournal — iPad Journal design experiments
// AGPL-3.0 License
//
// Settings → Experiments (Preview and Debug, on iPad) offers two alternative
// Journal designs. This file holds the stored choices and the layout math, so
// both can be tested without drawing a view.

import SwiftUI

/// Device-local choice. Release always uses the current design, whatever an
/// earlier Preview install may have stored.
enum JournalPadDesign: String, CaseIterable, Identifiable {
    case current, focus, table

    static let storageKey = "experiments.journalPadDesign"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .current: "Current"
        case .focus: "Focus"
        case .table: "Table"
        }
    }

    var detail: String {
        switch self {
        case .current: "Meals beside a day overview"
        case .focus: "One nutrient at a time, with a large gauge"
        case .table: "Large food pictures under your macro cards"
        }
    }

    static func resolved(stored: String?, in environment: OFJBuildEnvironment = .current) -> Self {
        guard environment != .release else { return .current }
        return stored.flatMap(Self.init(rawValue:)) ?? .current
    }
}

/// How the Table design arranges food.
enum JournalTableArrangement: String, CaseIterable, Identifiable {
    case byMeal, bySize, sideCards

    static let storageKey = "experiments.journalTableArrangement"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .byMeal: "By meal"
        case .bySize: "By size"
        case .sideCards: "Side cards"
        }
    }

    var detail: String {
        switch self {
        case .byMeal: "Four meals, every food the same size"
        case .bySize: "Bigger food added more of the chosen nutrient"
        case .sideCards: "Macro cards down the side, one row per meal"
        }
    }

    static func resolved(stored: String?) -> Self {
        stored.flatMap(Self.init(rawValue:)) ?? .byMeal
    }
}

extension EnvironmentValues {
    /// Set when the person started from a specific empty meal ("Add dinner").
    /// Logging screens use it instead of guessing the meal from the clock.
    @Entry var preferredMealType: MealType?
}

/// Layout math shared by the experimental iPad Journal designs.
nonisolated enum JournalPadMetrics {
    static let margin: CGFloat = 32
    static let foodGap: CGFloat = 18
    /// Smallest picture that still reads as food.
    static let minimumSide: CGFloat = 56

    /// Landscape arrangements need both the width and a wide shape: a 13-inch
    /// iPad in portrait is over 1,000 points wide.
    static func isWide(_ size: CGSize) -> Bool {
        size.width >= 900 && size.width > size.height
    }

    /// One row when every card fits, otherwise two even rows, otherwise as
    /// many columns as fit.
    static func cardColumns(count: Int, width: CGFloat, minimum: CGFloat, spacing: CGFloat) -> Int {
        guard count > 0 else { return 1 }
        let fitting = max(1, Int((width + spacing) / (minimum + spacing)))
        if fitting >= count { return count }
        let half = (count + 1) / 2
        return fitting >= half ? half : fitting
    }

    static func itemsPerRow(width: CGFloat, item: CGFloat, gap: CGFloat, limit: Int) -> Int {
        max(1, min(limit, Int((width + gap) / (item + gap))))
    }

    static func chunked<Element>(_ items: [Element], into size: Int) -> [[Element]] {
        guard size > 0 else { return [items] }
        return stride(from: 0, to: items.count, by: size).map {
            Array(items[$0..<min($0 + size, items.count)])
        }
    }

    /// Splits foods into rows of nearly equal length.
    static func evenRows<Element>(_ items: [Element], perRow: Int, minimumRows: Int = 1) -> [[Element]] {
        guard !items.isEmpty else { return [] }
        let needed = (items.count + max(1, perRow) - 1) / max(1, perRow)
        let rows = min(items.count, max(minimumRows, needed))
        return chunked(items, into: (items.count + rows - 1) / rows)
    }

    /// One picture size for the whole day, so size never suggests importance.
    static func mealFoodSide(columnWidth: CGFloat, height: CGFloat, perRow: Int, gap: CGFloat = foodGap) -> CGFloat {
        let count = CGFloat(max(1, perRow))
        let byWidth = (columnWidth - gap * (count - 1)) / count
        return min(216, max(88, min(byWidth, height)))
    }

    /// Picture area, not width, follows the amount, because people compare
    /// areas when they compare pictures.
    static func side(value: Double, top: Double, maximum: CGFloat) -> CGFloat {
        guard top > 0, value.isFinite else { return min(maximum, 120) }
        return max(minimumSide, maximum * CGFloat((max(0, value) / top).squareRoot()))
    }

    /// Largest top size at which every row still fits.
    static func maximumSide(
        rows: [[Double]], trailing: CGFloat, width: CGFloat, limit: CGFloat,
        minimumItem: CGFloat, gap: CGFloat = foodGap
    ) -> CGFloat {
        let top = rows.flatMap { $0 }.max() ?? 0
        var maximum = max(minimumSide, limit)
        func fits(_ candidate: CGFloat) -> Bool {
            rows.indices.allSatisfy { index in
                var total = rows[index].reduce(CGFloat(0)) {
                    $0 + max(minimumItem, side(value: $1, top: top, maximum: candidate))
                } + gap * CGFloat(max(0, rows[index].count - 1))
                if index == rows.count - 1, trailing > 0 { total += trailing + gap }
                return total <= width
            }
        }
        while maximum > minimumSide, !fits(maximum) { maximum -= 4 }
        return max(minimumSide, maximum)
    }

    /// The next main meal without food: the one after the latest logged meal.
    static func nextMeal(logged: Set<MealType>) -> MealType? {
        let meals: [MealType] = [.breakfast, .lunch, .dinner]
        let next = (meals.lastIndex(where: logged.contains) ?? -1) + 1
        return meals.indices.contains(next) ? meals[next] : nil
    }

    /// Amount eaten per half hour, oldest first.
    static func halfHourTotals(_ items: [(minuteOfDay: Int, value: Double)]) -> [(slot: Int, value: Double)] {
        var totals: [Int: Double] = [:]
        for item in items where item.value > 0 { totals[item.minuteOfDay / 30, default: 0] += item.value }
        return totals.sorted { $0.key < $1.key }.map { (slot: $0.key, value: $0.value) }
    }
}
