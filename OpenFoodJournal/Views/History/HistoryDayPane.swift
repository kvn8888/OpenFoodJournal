// OpenFoodJournal — History day beside the calendar (iPad Design B)
// AGPL-3.0 License
//
// In a wide iPad window History keeps the month calendar and trend in view
// and opens the selected day beside them: totals against goals, then each
// meal's foods. Entry edits belong to the Journal, so a food here offers
// "Open in Journal", which switches tabs and selects it beside its meal.

import SwiftUI

struct HistoryDayPane: View {
    @Environment(UserGoals.self) private var goals
    @Environment(AppNavigationRouter.self) private var navigation
    @Binding var date: Date

    private var isToday: Bool { Calendar.current.isDate(date, inSameDayAs: AppPresentationDate.now) }

    var body: some View {
        let day = Calendar.current.startOfDay(for: date)
        NutritionLogQuery(from: day, through: day) { analytics in
            let macros = NutritionMetric.macros(goals: goals)
            let entries = analytics.entries(on: day)
            let values = analytics.valuesByDate[day] ?? [:]
            let calories = values["macro:calories"]
            OFJInspectorPane(identifier: "history.day") {
                VStack(alignment: .leading, spacing: OFJSpace.s16) {
                    header(entryCount: entries.count)
                    totals(calories: calories, values: values, macros: macros, hasEntries: !entries.isEmpty)
                    meals(entries)
                }
            } bar: {
                HStack {
                    Button {
                        navigation.openJournal(on: day)
                    } label: {
                        Label("Open in Journal", systemImage: "book.pages")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut("j", modifiers: .command)
                    .accessibilityIdentifier("history.day.open-journal")
                }
                .padding(.horizontal, OFJSpace.s20)
                .padding(.vertical, OFJSpace.s12)
                .background(.bar)
            }
        }
    }

    private func header(entryCount: Int) -> some View {
        HStack(alignment: .center, spacing: OFJSpace.s8) {
            VStack(alignment: .leading, spacing: OFJSpace.s2) {
                Text(date.formatted(.dateTime.weekday(.wide)))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(date.formatted(.dateTime.month(.wide).day().year()))
                    .font(.title2.weight(.bold))
                    .ofjNumericTextTransition(value: date.timeIntervalSinceReferenceDate,
                                              trigger: date.formatted(date: .complete, time: .omitted))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(date.formatted(date: .complete, time: .omitted)), \(entryCount) entries")
            .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .accessibilityLabel("Previous day")
            Button { shift(1) } label: { Image(systemName: "chevron.right") }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(isToday)
                .accessibilityLabel("Next day")
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
    }

    @ViewBuilder
    private func totals(calories: Double?, values: [String: Double], macros: [NutritionMetric], hasEntries: Bool) -> some View {
        VStack(alignment: .leading, spacing: OFJSpace.s12) {
            if hasEntries {
                HStack(alignment: .firstTextBaseline, spacing: OFJSpace.s6) {
                    Text(NutritionFormat.number(calories ?? 0))
                        .font(OFJType.nutritionDisplay)
                        .ofjNumericTextTransition(value: calories ?? 0)
                    Text("/ \(NutritionFormat.number(goals.dailyCalories)) kcal")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(macros.filter { $0.id != "macro:calories" }) { metric in
                    NutritionProgressRow(metric: metric, value: values[metric.id])
                }
            } else {
                // A day with nothing logged is not a logged zero.
                Label("Nothing logged", systemImage: "circle.dashed")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text("No meals were recorded for this day.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(OFJSpace.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: .rect(cornerRadius: OFJRadius.card))
    }

    @ViewBuilder
    private func meals(_ entries: [NutritionEntry]) -> some View {
        ForEach(MealType.allCases) { meal in
            let mealEntries = entries.filter { $0.mealType == meal }.sorted { $0.timestamp < $1.timestamp }
            if !mealEntries.isEmpty {
                VStack(alignment: .leading, spacing: OFJSpace.s8) {
                    HStack {
                        Label(meal.rawValue, systemImage: meal.systemImage).font(.headline)
                        Spacer()
                        Text("\(NutritionFormat.number(mealEntries.reduce(0) { $0 + $1.calories })) kcal")
                            .font(.subheadline)
                    }
                    .foregroundStyle(.secondary)
                    ForEach(mealEntries) { entry in
                        Button {
                            navigation.openJournal(on: date, entryID: entry.id)
                        } label: {
                            HStack(spacing: OFJSpace.s12) {
                                VStack(alignment: .leading, spacing: OFJSpace.s2) {
                                    Text(entry.name).font(OFJType.rowTitle).lineLimit(2)
                                    Text("\(Int(entry.calories)) kcal")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: OFJSpace.s8)
                                FoodMacroPill(protein: entry.protein, carbs: entry.carbs, fat: entry.fat)
                                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, OFJSpace.s6)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .hoverEffect(.highlight)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(entry.name), \(Int(entry.calories)) kilocalories")
                        .accessibilityHint("Opens this food beside its meal in the Journal.")
                        .accessibilityIdentifier("history.day.entry")
                    }
                }
                .padding(OFJSpace.s16)
                .background(.background, in: .rect(cornerRadius: OFJRadius.card))
            }
        }
    }

    private func shift(_ days: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: days, to: date) else { return }
        withAnimation(OFJMotion.standardSpring) {
            date = min(Calendar.current.startOfDay(for: next), Calendar.current.startOfDay(for: AppPresentationDate.now))
        }
    }
}
