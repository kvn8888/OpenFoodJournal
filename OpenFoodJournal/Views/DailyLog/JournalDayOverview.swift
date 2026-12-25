// OpenFoodJournal — iPad Journal day overview (Design A)
// AGPL-3.0 License
//
// The second column of the iPad Journal answers "how is the selected day
// going?" while the meals stay in view: what is left against each tracked
// goal, which meals supplied the focused nutrient, and which Shelf foods fit
// the rest of the day. Every value is derived from the same render-time
// `JournalDayTotals` snapshot the calendar and meal list use.

import SwiftUI
import SwiftData

// MARK: - Values

/// One tracked goal for the selected day. Pure value so tests and both
/// layouts (overview column and portrait band) format it identically.
struct JournalNutrientGoal: Identifiable, Equatable {
    let id: String
    let label: String
    let unit: String
    let value: Double
    let goal: Double
    let color: Color

    var hasGoal: Bool { goal.isFinite && goal > 0 }
    var remaining: Double { goal - value }
    var isOver: Bool { hasGoal && value > goal + 0.5 }
    var progress: Double { hasGoal ? max(0, value / goal) : 0 }

    /// "47 g left" / "12 g over" / "Goal met".
    var remainingText: String {
        guard hasGoal else { return "No goal" }
        if isOver { return "\(NutritionFormat.number(value - goal)) \(unit) over" }
        if remaining < 0.5 { return "Goal met" }
        return "\(NutritionFormat.number(remaining)) \(unit) left"
    }

    var amountText: String {
        "\(NutritionFormat.number(value)) / \(NutritionFormat.number(goal)) \(unit)"
    }

    /// VoiceOver: "Protein, 103 of 150 grams, 47 grams left".
    var accessibilitySummary: String {
        let spokenUnit = JournalNutrientGoal.spokenUnit(unit)
        guard hasGoal else { return "\(label), \(NutritionFormat.number(value)) \(spokenUnit)" }
        let status: String
        if isOver {
            status = "\(NutritionFormat.number(value - goal)) \(spokenUnit) over goal"
        } else if remaining < 0.5 {
            status = "goal met"
        } else {
            status = "\(NutritionFormat.number(remaining)) \(spokenUnit) left"
        }
        return "\(label), \(NutritionFormat.number(value)) of \(NutritionFormat.number(goal)) \(spokenUnit), \(status)"
    }

    static func spokenUnit(_ unit: String) -> String {
        switch unit.lowercased() {
        case "g": "grams"
        case "mg": "milligrams"
        case "mcg", "µg", "μg": "micrograms"
        case "kcal": "kilocalories"
        default: unit
        }
    }

    static func value(for id: String, in totals: JournalDayTotals) -> Double {
        switch MacroNutrientID(rawValue: id) {
        case .protein: totals.protein
        case .carbs: totals.carbs
        case .fat: totals.fat
        case .calories: totals.calories
        case nil: totals.micronutrients[id] ?? 0
        }
    }
}

@MainActor
enum JournalNutrientCatalog {
    static let caloriesID = MacroNutrientID.calories.rawValue
    static let defaultSlots = [
        MacroNutrientID.protein.rawValue, MacroNutrientID.carbs.rawValue, MacroNutrientID.fat.rawValue,
    ]

    static func slotIDs(_ preferences: Preferences?) -> [String] {
        guard let p = preferences else { return defaultSlots }
        return [p.ringSlot1, p.ringSlot2, p.ringSlot3, p.ringSlot4, p.ringSlot5]
    }

    static func calories(totals: JournalDayTotals, goals: UserGoals) -> JournalNutrientGoal {
        JournalNutrientGoal(
            id: caloriesID, label: "Calories", unit: "kcal",
            value: totals.calories, goal: goals.dailyCalories, color: OFJColor.calories
        )
    }

    /// The user's configured ring slots, in order, without calories (which
    /// has its own headline) or empty slots. Matches the iPhone ring row.
    static func tracked(slotIDs: [String], totals: JournalDayTotals, goals: UserGoals) -> [JournalNutrientGoal] {
        var seen: Set<String> = [caloriesID]
        var result: [JournalNutrientGoal] = []
        for (index, id) in slotIDs.enumerated() where !seen.contains(id) {
            if let macro = MacroNutrientID(rawValue: id) {
                let goal: Double = switch macro {
                case .protein: goals.dailyProtein
                case .carbs: goals.dailyCarbs
                case .fat: goals.dailyFat
                case .calories: goals.dailyCalories
                }
                result.append(JournalNutrientGoal(
                    id: id, label: macro.label, unit: macro.unit,
                    value: JournalNutrientGoal.value(for: id, in: totals), goal: goal, color: macroColor(macro)
                ))
                seen.insert(id)
            } else if let nutrient = KnownMicronutrients.nutrient(forID: id) {
                result.append(JournalNutrientGoal(
                    id: nutrient.id, label: nutrient.name, unit: nutrient.unit,
                    value: JournalNutrientGoal.value(for: nutrient.id, in: totals),
                    goal: goals.target(for: nutrient), color: microColor(index)
                ))
                seen.insert(id)
            }
        }
        return result
    }

    static func macroColor(_ macro: MacroNutrientID) -> Color {
        switch macro {
        case .protein: OFJColor.journalProtein
        case .carbs: OFJColor.journalCarbohydrates
        case .fat: OFJColor.journalFat
        case .calories: OFJColor.calories
        }
    }

    private static func microColor(_ index: Int) -> Color {
        [Color.teal, Color.pink, Color.indigo, Color.mint, Color.brown][index % 5]
    }
}

/// How much of the focused nutrient each meal supplied on the selected day.
struct JournalMealContribution: Identifiable, Equatable {
    let meal: MealType
    let value: Double
    let entryCount: Int
    var id: MealType { meal }

    @MainActor
    static func make(log: DailyLog?, nutrientID: String) -> [JournalMealContribution] {
        MealType.allCases.map { meal in
            let entries = log?.entries(for: meal) ?? []
            let totals = JournalDayTotals(entries: entries)
            return JournalMealContribution(
                meal: meal,
                value: JournalNutrientGoal.value(for: nutrientID, in: totals),
                entryCount: entries.count
            )
        }
    }
}

// MARK: - Overview column (landscape / wide windows)

struct JournalDayOverviewColumn: View {
    let date: Date
    let log: DailyLog?
    let totals: JournalDayTotals
    @Binding var focusedNutrientID: String
    let onSelectMeal: (MealType) -> Void
    let onLogSuggestion: (SavedFood, ShelfRecommendation) -> Void

    @Environment(UserGoals.self) private var goals
    @Query private var preferences: [Preferences]

    var body: some View {
        let tracked = JournalNutrientCatalog.tracked(
            slotIDs: JournalNutrientCatalog.slotIDs(preferences.first), totals: totals, goals: goals
        )
        let calories = JournalNutrientCatalog.calories(totals: totals, goals: goals)
        let focused = ([calories] + tracked).first { $0.id == focusedNutrientID } ?? tracked.first ?? calories

        ScrollView {
            VStack(alignment: .leading, spacing: OFJSpace.s16) {
                JournalRemainingCard(
                    date: date,
                    calories: calories,
                    tracked: tracked,
                    focusedNutrientID: $focusedNutrientID
                )
                JournalMealContributionCard(
                    nutrient: focused,
                    contributions: JournalMealContribution.make(log: log, nutrientID: focused.id),
                    onSelectMeal: onSelectMeal
                )
                JournalShelfFitsCard(date: date, onLog: onLogSuggestion)
                JournalAllNutrientsLink(date: date)
            }
            .padding(.vertical, OFJSpace.s12)
            .padding(.bottom, OFJSpace.s24)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Day overview")
        .accessibilityIdentifier("journal.overview")
    }
}

/// Opens every nutrient for the selected day.
struct JournalAllNutrientsLink: View {
    let date: Date

    var body: some View {
        NavigationLink {
            NutritionDetailView(referenceDate: date)
        } label: {
            HStack {
                Label("All nutrients for this day", systemImage: "chart.bar.doc.horizontal")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, OFJSpace.s16)
            .frame(minHeight: OFJLayout.minimumHitTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(JournalOverviewSurface())
        .accessibilityIdentifier("journal.overview.all-nutrients")
    }
}

/// Quiet surface for charts and summaries; material stays on controls.
struct JournalOverviewSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: OFJRadius.card, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.72))
                    .overlay {
                        RoundedRectangle(cornerRadius: OFJRadius.card, style: .continuous)
                            .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06), lineWidth: 1)
                    }
            }
    }
}

struct JournalRemainingCard: View {
    let date: Date
    let calories: JournalNutrientGoal
    let tracked: [JournalNutrientGoal]
    @Binding var focusedNutrientID: String

    private var isToday: Bool { Calendar.current.isDate(date, inSameDayAs: AppPresentationDate.now) }

    var body: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s14) {
            VStack(alignment: .leading, spacing: OFJSpace.s4) {
                Text(isToday ? "Today" : date.formatted(.dateTime.weekday(.wide)))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                HStack(alignment: .firstTextBaseline, spacing: OFJSpace.s6) {
                    Text(calories.isOver
                         ? NutritionFormat.number(calories.value - calories.goal)
                         : NutritionFormat.number(max(0, calories.remaining)))
                        .font(OFJType.nutritionDisplay)
                        .contentTransition(.numericText(value: calories.remaining))
                    Text(calories.isOver ? "kcal over" : "kcal left")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                JournalGoalBar(progress: calories.progress, color: calories.color, height: 8)
                Text("\(NutritionFormat.number(calories.value)) of \(NutritionFormat.number(calories.goal)) kcal eaten")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(calories.accessibilitySummary)
            .accessibilityIdentifier("journal.overview.calories")

            if !tracked.isEmpty {
                Divider()
                VStack(spacing: OFJSpace.s4) {
                    ForEach(tracked) { nutrient in
                        JournalNutrientRow(
                            nutrient: nutrient,
                            isFocused: nutrient.id == focusedNutrientID
                        ) {
                            withAnimation(OFJMotion.standardSpring) { focusedNutrientID = nutrient.id }
                        }
                    }
                }
            }
        }
        .padding(OFJSpace.s16)
        .modifier(JournalOverviewSurface())
    }
}

private struct JournalNutrientRow: View {
    let nutrient: JournalNutrientGoal
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: OFJSpace.s6) {
                HStack(alignment: .firstTextBaseline, spacing: OFJSpace.s8) {
                    Circle()
                        .fill(nutrient.color)
                        .frame(width: 9, height: 9)
                    Text(nutrient.label)
                        .font(.subheadline.weight(.semibold))
                    Text(nutrient.amountText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer(minLength: OFJSpace.s8)
                    Text(nutrient.remainingText)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(nutrient.isOver ? OFJColor.calendarOverGoalRGB.color : .primary)
                        .contentTransition(.numericText(value: nutrient.remaining))
                }
                JournalGoalBar(progress: nutrient.progress, color: nutrient.color, height: 6)
            }
            .padding(.horizontal, OFJSpace.s8)
            .padding(.vertical, OFJSpace.s8)
            .background {
                RoundedRectangle(cornerRadius: OFJRadius.control, style: .continuous)
                    .fill(isFocused ? nutrient.color.opacity(0.14) : Color.clear)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nutrient.accessibilitySummary)
        .accessibilityHint("Shows which meals supplied \(nutrient.label.lowercased()).")
        .accessibilityAddTraits(isFocused ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("journal.overview.nutrient.\(nutrient.id)")
    }
}

struct JournalGoalBar: View {
    let progress: Double
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(color.gradient)
                    .frame(width: proxy.size.width * min(1, max(0, progress)))
                if progress > 1 {
                    // A thin marker at the goal keeps "over" legible without colour alone.
                    Rectangle()
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: 2)
                        .offset(x: proxy.size.width * (1 / progress) - 1)
                }
            }
        }
        .frame(height: height)
        .animation(OFJMotion.standardSpring, value: progress)
        .accessibilityHidden(true)
    }
}

struct JournalMealContributionCard: View {
    let nutrient: JournalNutrientGoal
    let contributions: [JournalMealContribution]
    let onSelectMeal: (MealType) -> Void

    var body: some View {
        let total = contributions.reduce(0) { $0 + $1.value }
        VStack(alignment: .leading, spacing: OFJSpace.s12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(nutrient.label) by meal")
                    .font(.headline)
                Spacer()
                Text("\(NutritionFormat.number(total)) \(nutrient.unit)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            // Proportional strip: one segment per meal that supplied any amount.
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(Array(contributions.enumerated()), id: \.element.id) { index, item in
                        if item.value > 0, total > 0 {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(nutrient.color.opacity(1 - Double(index) * 0.2))
                                .frame(width: max(4, (proxy.size.width - 6) * item.value / total))
                        }
                    }
                }
            }
            .frame(height: 10)
            .accessibilityHidden(true)

            VStack(spacing: 0) {
                ForEach(Array(contributions.enumerated()), id: \.element.id) { index, item in
                    Button { onSelectMeal(item.meal) } label: {
                        HStack(spacing: OFJSpace.s12) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(item.entryCount > 0 ? nutrient.color.opacity(1 - Double(index) * 0.2) : Color.secondary.opacity(0.25))
                                .frame(width: 10, height: 10)
                            Label(item.meal.rawValue, systemImage: item.meal.systemImage)
                                .font(.subheadline)
                                .foregroundStyle(item.entryCount > 0 ? .primary : .secondary)
                            Spacer()
                            if item.entryCount > 0 {
                                Text("\(NutritionFormat.number(item.value)) \(nutrient.unit)")
                                    .font(.subheadline.weight(.medium).monospacedDigit())
                                    .contentTransition(.numericText(value: item.value))
                                Text(total > 0 ? "\(Int((item.value / total * 100).rounded()))%" : "–")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 36, alignment: .trailing)
                            } else {
                                Text("Not logged")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .frame(minHeight: OFJLayout.minimumHitTarget)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(item.entryCount == 0)
                    .hoverEffect(.highlight)
                    .accessibilityLabel(item.entryCount > 0
                        ? "\(item.meal.rawValue), \(NutritionFormat.number(item.value)) \(JournalNutrientGoal.spokenUnit(nutrient.unit)) of \(nutrient.label.lowercased())"
                        : "\(item.meal.rawValue), not logged")
                    .accessibilityHint(item.entryCount > 0 ? "Scrolls the journal to this meal." : "")
                    .accessibilityIdentifier("journal.overview.meal.\(item.meal.rawValue.lowercased())")
                    if index < contributions.count - 1 { Divider() }
                }
            }
        }
        .padding(OFJSpace.s16)
        .modifier(JournalOverviewSurface())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.overview.by-meal")
    }
}

/// Shelf suggestions for the selected day, from the same engine Food Bank
/// uses. Hidden entirely when Shelf is off or nothing qualifies yet.
struct JournalShelfFitsCard: View {
    let date: Date
    let onLog: (SavedFood, ShelfRecommendation) -> Void

    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(UserGoals.self) private var goals
    @Query private var foods: [SavedFood]
    @Query private var preferences: [Preferences]

    var body: some View {
        let recommendations = ShelfSuggestionProvider.recommendations(
            foods: foods, preferences: preferences.first, goals: goals,
            nutritionStore: nutritionStore, logDate: date
        )
        if !recommendations.isEmpty {
            VStack(alignment: .leading, spacing: OFJSpace.s8) {
                VStack(alignment: .leading, spacing: OFJSpace.s2) {
                    Text("Fits for the rest of the day")
                        .font(.headline)
                    Text("From foods on your Shelf")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(recommendations) { recommendation in
                    if let food = foods.first(where: { $0.id == recommendation.foodID }) {
                        JournalShelfRow(food: food, recommendation: recommendation) {
                            onLog(food, recommendation)
                        }
                    }
                }
            }
            .padding(OFJSpace.s16)
            .modifier(JournalOverviewSurface())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("journal.overview.shelf")
        }
    }
}

private struct JournalShelfRow: View {
    let food: SavedFood
    let recommendation: ShelfRecommendation
    let onLog: () -> Void

    var body: some View {
        let multiplier = recommendation.servingMultiplier
        HStack(spacing: OFJSpace.s12) {
            Text(food.emoji ?? "🍽️")
                .font(.title2)
                .frame(width: 36, height: 36)
                .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: OFJSpace.s2) {
                Text(food.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(recommendation.quantityText) \(recommendation.unit) · \(NutritionFormat.number(food.calories * multiplier)) kcal · \(NutritionFormat.number(food.protein * multiplier)) g protein")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: OFJSpace.s4)
            Button("Log", action: onLog)
                .buttonStyle(.glass)
                .controlSize(.small)
                .accessibilityLabel("Log \(food.name)")
                .accessibilityHint("Opens an editable food log with the suggested amount.")
        }
        .padding(.vertical, OFJSpace.s4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.overview.shelf.\(food.id.uuidString)")
    }
}

// MARK: - Portrait / medium width band

/// One row of goal tiles above the meals. Deliberately short so the first
/// meal stays on screen in iPad portrait.
struct JournalGoalBand: View {
    let totals: JournalDayTotals
    @Binding var focusedNutrientID: String

    @Environment(UserGoals.self) private var goals
    @Query private var preferences: [Preferences]

    var body: some View {
        let tracked = JournalNutrientCatalog.tracked(
            slotIDs: JournalNutrientCatalog.slotIDs(preferences.first), totals: totals, goals: goals
        )
        let calories = JournalNutrientCatalog.calories(totals: totals, goals: goals)
        // Equal columns; calories spans two so its headline reads first.
        Grid(horizontalSpacing: OFJSpace.s8) {
            GridRow {
                JournalGoalTile(nutrient: calories, isFocused: false, emphasized: true, action: nil)
                    .gridCellColumns(2)
                ForEach(tracked) { nutrient in
                    JournalGoalTile(nutrient: nutrient, isFocused: nutrient.id == focusedNutrientID, emphasized: false) {
                        withAnimation(OFJMotion.standardSpring) { focusedNutrientID = nutrient.id }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Daily goals")
        .accessibilityIdentifier("journal.goal-band")
    }
}

private struct JournalGoalTile: View {
    let nutrient: JournalNutrientGoal
    let isFocused: Bool
    let emphasized: Bool
    let action: (() -> Void)?

    var body: some View {
        let content = VStack(alignment: .leading, spacing: OFJSpace.s6) {
            Text(nutrient.label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(nutrient.remainingText)
                .font((emphasized ? Font.title3 : Font.subheadline).weight(.bold).monospacedDigit())
                .foregroundStyle(nutrient.isOver ? OFJColor.calendarOverGoalRGB.color : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .contentTransition(.numericText(value: nutrient.remaining))
            JournalGoalBar(progress: nutrient.progress, color: nutrient.color, height: 5)
            Text(nutrient.amountText)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(OFJSpace.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: OFJRadius.compactCard, style: .continuous)
                .fill(isFocused ? nutrient.color.opacity(0.16) : Color.clear)
        }
        .modifier(JournalOverviewSurface())

        if let action {
            Button(action: action) { content.frame(maxWidth: .infinity).contentShape(.rect) }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(nutrient.accessibilitySummary)
                .accessibilityAddTraits(isFocused ? [.isButton, .isSelected] : .isButton)
                .accessibilityIdentifier("journal.goal.\(nutrient.id)")
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(nutrient.accessibilitySummary)
                .accessibilityIdentifier("journal.goal.\(nutrient.id)")
        }
    }
}
