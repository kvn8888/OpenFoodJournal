// OpenFoodJournal — experimental iPad Journal design tests
// AGPL-3.0 License

import Foundation
import SwiftUI
import Testing
@testable import OpenFoodJournal

@MainActor
struct JournalPadDesignTests {
    @Test("Release keeps the current design; unknown values fall back")
    func storedChoices() {
        #expect(JournalPadDesign.resolved(stored: nil, in: .preview) == .current)
        #expect(JournalPadDesign.resolved(stored: "table", in: .preview) == .table)
        #expect(JournalPadDesign.resolved(stored: "bento", in: .debug) == .current)
        #expect(JournalPadDesign.resolved(stored: "focus", in: .release) == .current)
        #expect(JournalTableArrangement.resolved(stored: nil) == .byMeal)
        #expect(JournalTableArrangement.resolved(stored: "bySize") == .bySize)
    }

    @Test("a 13-inch iPad is wide only in landscape")
    func wideShape() {
        #expect(JournalPadMetrics.isWide(CGSize(width: 1376, height: 940)))
        #expect(!JournalPadMetrics.isWide(CGSize(width: 1032, height: 1280)))
        #expect(!JournalPadMetrics.isWide(CGSize(width: 700, height: 500)))
    }

    @Test("cards use one row, then two even rows, then what fits")
    func cardColumns() {
        #expect(JournalPadMetrics.cardColumns(count: 6, width: 1312, minimum: 146, spacing: 8) == 6)
        #expect(JournalPadMetrics.cardColumns(count: 6, width: 680, minimum: 146, spacing: 8) == 3)
        #expect(JournalPadMetrics.cardColumns(count: 5, width: 680, minimum: 146, spacing: 8) == 3)
        #expect(JournalPadMetrics.cardColumns(count: 6, width: 680, minimum: 300, spacing: 8) == 2)
        #expect(JournalPadMetrics.cardColumns(count: 0, width: 680, minimum: 146, spacing: 8) == 1)
    }

    @Test("rows stay nearly equal and keep every food in order")
    func rows() {
        let nine = Array(1...9)
        #expect(JournalPadMetrics.evenRows(nine, perRow: 5) == [[1, 2, 3, 4, 5], [6, 7, 8, 9]])
        #expect(JournalPadMetrics.evenRows([1, 2, 3, 4], perRow: 5, minimumRows: 2) == [[1, 2], [3, 4]])
        #expect(JournalPadMetrics.evenRows([1], perRow: 5, minimumRows: 2) == [[1]])
        #expect(JournalPadMetrics.evenRows([Int](), perRow: 5).isEmpty)
    }

    @Test("picture area follows the amount and every row fits")
    func pictureSizes() {
        #expect(JournalPadMetrics.side(value: 400, top: 400, maximum: 300) == 300)
        #expect(JournalPadMetrics.side(value: 100, top: 400, maximum: 300) == 150)
        #expect(JournalPadMetrics.side(value: 0, top: 400, maximum: 300) == JournalPadMetrics.minimumSide)
        // Nothing logged for this nutrient: all the same size.
        #expect(JournalPadMetrics.side(value: 0, top: 0, maximum: 300) == 120)

        let values: [Double] = [380, 320, 60, 105, 610, 140, 160, 420, 150]
        let maximum = JournalPadMetrics.maximumSide(
            rows: [values], trailing: 0, width: 1312, limit: 360, minimumItem: 104
        )
        let used = values.reduce(CGFloat(0)) {
            $0 + max(104, JournalPadMetrics.side(value: $1, top: 610, maximum: maximum))
        } + JournalPadMetrics.foodGap * 8
        #expect(used <= 1312)
        #expect(maximum > 150)
        // The add plate takes room from the last row.
        #expect(JournalPadMetrics.maximumSide(rows: [values], trailing: 140, width: 1312, limit: 360, minimumItem: 104) < maximum)
    }

    @Test("the next meal follows the latest logged main meal")
    func nextMeal() {
        #expect(JournalPadMetrics.nextMeal(logged: []) == .breakfast)
        #expect(JournalPadMetrics.nextMeal(logged: [.snack]) == .breakfast)
        #expect(JournalPadMetrics.nextMeal(logged: [.breakfast, .lunch, .snack]) == .dinner)
        #expect(JournalPadMetrics.nextMeal(logged: [.lunch]) == .dinner)
        #expect(JournalPadMetrics.nextMeal(logged: [.dinner]) == nil)
    }

    @Test("foods eaten in the same half hour share a bar")
    func timeline() {
        let bars = JournalPadMetrics.halfHourTotals([(735, 5), (480, 10), (495, 20), (720, 0)])
        #expect(bars.map(\.slot) == [16, 24])
        #expect(bars.map(\.value) == [30, 5])
    }

    @Test("card text states what is left or over")
    func cardAmounts() {
        func goal(_ value: Double, _ goal: Double, unit: String = "g") -> JournalNutrientGoal {
            JournalNutrientGoal(id: "x", label: "Vitamin C", unit: unit, value: value, goal: goal, color: .blue)
        }
        #expect(goal(20, 28).cardAmount == ("8", "g left"))
        #expect(goal(285, 250).cardAmount == ("35", "g over"))
        #expect(goal(1_470, 2_200, unit: "kcal").cardAmount == ("730", "left"))
        #expect(goal(12, 0).cardAmount == ("12", "g"))
        #expect(goal(1, 2).sentenceName == "vitamin C")
    }

    @Test("the sentence names one leader only when there is one")
    func sentence() {
        let nutrient = JournalNutrientGoal(id: "p", label: "Protein", unit: "g", value: 0, goal: 150, color: .blue)
        func food(_ name: String, _ value: Double) -> JournalPadFood {
            JournalPadFood(entry: NutritionEntry(name: name, mealType: .lunch, calories: 1, protein: value, carbs: 0, fat: 0), value: value)
        }
        #expect(JournalPadSentence.mostAdded([], nutrient: nutrient) == "Nothing logged yet")
        #expect(JournalPadSentence.mostAdded([food("Water", 0)], nutrient: nutrient) == "No protein logged yet")
        #expect(JournalPadSentence.mostAdded([food("LACTAID Milk", 8), food("Rice", 3)], nutrient: nutrient) == "LACTAID Milk added the most protein")
        #expect(JournalPadSentence.mostAdded([food("A", 8), food("B", 8)], nutrient: nutrient) == "2 foods tied for the most protein")
    }
}
