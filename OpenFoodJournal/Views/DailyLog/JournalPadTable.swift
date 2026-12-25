// OpenFoodJournal — Table: large food pictures on the iPad Journal
// AGPL-3.0 License

import SwiftUI

private struct JournalPadMealTitle: View {
    let meal: MealType
    let foods: [JournalPadFood]
    let nutrient: JournalNutrientGoal
    var stacked = false

    var body: some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: OFJSpace.s2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: OFJSpace.s8))
        let total = foods.reduce(0) { $0 + $1.value }
        layout {
            Text(meal.rawValue).font(.title2.bold())
            if !foods.isEmpty {
                Text(nutrient.amount(total))
                    .font(.body.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: total))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Four meals in a grid. Every food is the same size.
struct JournalTableByMeal: View {
    let nutrient: JournalNutrientGoal
    let foods: [JournalPadFood]
    let actions: JournalPadActions
    let width: CGFloat
    let height: CGFloat
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var minimumItem: CGFloat = 104
    @ScaledMetric(relativeTo: .subheadline) private var textHeight: CGFloat = 96

    var body: some View {
        let columns = dynamicTypeSize.isAccessibilitySize || width < 600 ? 1 : 2
        let gutter = OFJSpace.s24
        let columnWidth = (width - gutter * CGFloat(columns - 1)) / CGFloat(columns)
        let gap = JournalPadMetrics.foodGap
        let limit = JournalPadMetrics.itemsPerRow(width: columnWidth, item: minimumItem, gap: gap, limit: 3)
        let busiest = MealType.allCases.map { foods(for: $0).count }.max() ?? 1
        let perRow = max(1, min(limit, busiest))
        let rowHeight = height / 2
        let side = JournalPadMetrics.mealFoodSide(
            columnWidth: columnWidth, height: rowHeight - textHeight - 32, perRow: perRow
        )
        VStack(spacing: 0) {
            ForEach(Array(JournalPadMetrics.chunked(MealType.allCases, into: columns).enumerated()), id: \.offset) { _, meals in
                HStack(alignment: .top, spacing: gutter) {
                    ForEach(meals) { meal in
                        let items = foods(for: meal)
                        VStack(spacing: OFJSpace.s8) {
                            JournalPadMealTitle(meal: meal, foods: items, nutrient: nutrient)
                            if items.isEmpty {
                                JournalPadAddPlate(meal: meal, nutrient: nutrient, side: max(120, side * 0.9), actions: actions)
                                    .padding(.top, OFJSpace.s4)
                            } else {
                                ForEach(Array(JournalPadMetrics.chunked(items, into: perRow).enumerated()), id: \.offset) { _, row in
                                    HStack(alignment: .foodBase, spacing: gap) {
                                        ForEach(row) { food in
                                            JournalPadFoodButton(
                                                food: food, nutrient: nutrient,
                                                style: .plate(side: side, width: max(side, minimumItem), showsTime: false),
                                                actions: actions
                                            )
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(minHeight: rowHeight, alignment: .top)
            }
        }
        .padding(.top, OFJSpace.s8)
    }

    private func foods(for meal: MealType) -> [JournalPadFood] { foods.filter { $0.entry.mealType == meal } }
}

/// Foods in the order eaten. Picture area follows the chosen nutrient.
struct JournalTableBySize: View {
    let nutrient: JournalNutrientGoal
    let foods: [JournalPadFood]
    let actions: JournalPadActions
    let width: CGFloat
    let height: CGFloat
    let isWide: Bool
    @ScaledMetric(relativeTo: .subheadline) private var minimumItem: CGFloat = 104
    @ScaledMetric(relativeTo: .subheadline) private var textHeight: CGFloat = 100

    var body: some View {
        let gap = JournalPadMetrics.foodGap
        let next = JournalPadMetrics.nextMeal(logged: Set(foods.map(\.entry.mealType)))
        let plate: CGFloat = next == nil ? 0 : 140
        let perRow = JournalPadMetrics.itemsPerRow(width: width - plate, item: minimumItem, gap: gap, limit: isWide ? 9 : 5)
        let rows = JournalPadMetrics.evenRows(foods, perRow: perRow, minimumRows: !isWide && foods.count > 3 ? 2 : 1)
        let top = foods.map(\.value).max() ?? 0
        let total = foods.reduce(0) { $0 + $1.value }
        let rowHeight = max(230, (height - 110) / CGFloat(max(1, rows.count)))
        let maximum = JournalPadMetrics.maximumSide(
            rows: rows.map { $0.map(\.value) }, trailing: plate, width: width,
            limit: min(360, rowHeight - textHeight), minimumItem: minimumItem
        )
        VStack(spacing: 0) {
            VStack(spacing: OFJSpace.s6) {
                Text(JournalPadSentence.mostAdded(foods, nutrient: nutrient))
                    .font(.title.bold())
                if top > 0 {
                    Text("\(JournalNutrientGoal.short(top)) of \(nutrient.amount(total)). Bigger food added more \(nutrient.sentenceName).")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 96)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("journal.pad.sentence")

            if rows.isEmpty, let next {
                JournalPadAddPlate(meal: next, nutrient: nutrient, side: 200, actions: actions)
                    .padding(.top, OFJSpace.s40)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(alignment: .foodBase, spacing: gap) {
                    ForEach(row) { food in
                        let side = JournalPadMetrics.side(value: food.value, top: top, maximum: maximum)
                        JournalPadFoodButton(
                            food: food, nutrient: nutrient,
                            style: .plate(side: side, width: max(side, minimumItem), showsTime: true),
                            actions: actions
                        )
                    }
                    if index == rows.count - 1, let next {
                        JournalPadAddPlate(meal: next, nutrient: nutrient, side: plate, actions: actions)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: rowHeight)
            }
        }
    }
}

/// One row per meal, beside a fixed column of macro cards.
struct JournalTableRows: View {
    let nutrient: JournalNutrientGoal
    let foods: [JournalPadFood]
    let actions: JournalPadActions
    let width: CGFloat
    let height: CGFloat
    let isWide: Bool
    @ScaledMetric(relativeTo: .title2) private var titleWidth: CGFloat = 140
    @ScaledMetric(relativeTo: .subheadline) private var minimumItem: CGFloat = 128

    var body: some View {
        let side: CGFloat = isWide ? 104 : 128
        let item = max(side, minimumItem)
        let gap = JournalPadMetrics.foodGap
        let foodWidth = width - (isWide ? titleWidth + gap : 0)
        let perRow = JournalPadMetrics.itemsPerRow(width: foodWidth, item: item, gap: gap, limit: 8)
        VStack(spacing: 0) {
            ForEach(MealType.allCases) { meal in
                let items = foods.filter { $0.entry.mealType == meal }
                let layout = isWide
                    ? AnyLayout(HStackLayout(alignment: .center, spacing: gap))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: OFJSpace.s4))
                layout {
                    JournalPadMealTitle(meal: meal, foods: items, nutrient: nutrient, stacked: isWide)
                        .frame(width: isWide ? titleWidth : nil, alignment: .leading)
                    VStack(alignment: .leading, spacing: OFJSpace.s8) {
                        if items.isEmpty {
                            JournalPadAddPlate(meal: meal, nutrient: nutrient, side: item, actions: actions)
                        }
                        ForEach(Array(JournalPadMetrics.chunked(items, into: perRow).enumerated()), id: \.offset) { _, row in
                            HStack(alignment: .foodBase, spacing: gap) {
                                ForEach(row) { food in
                                    JournalPadFoodButton(
                                        food: food, nutrient: nutrient,
                                        style: .plate(side: side, width: item, showsTime: false), actions: actions
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, OFJSpace.s8)
                .frame(maxWidth: .infinity, minHeight: height / 4, alignment: .leading)
                .overlay(alignment: .top) {
                    if meal != MealType.allCases.first { Divider() }
                }
            }
        }
    }
}
