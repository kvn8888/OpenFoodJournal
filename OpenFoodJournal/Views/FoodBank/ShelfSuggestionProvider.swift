// OpenFoodJournal — Shared Shelf suggestion inputs
// AGPL-3.0 License
//
// Food Bank and the iPad Journal overview both show Shelf suggestions for a
// selected day. They must rank the same foods the same way, so the mapping
// from SwiftData rows into the pure `ShelfRecommendationEngine` lives here.

import Foundation

@MainActor
enum ShelfSuggestionProvider {
    static func recommendations(
        foods: [SavedFood],
        preferences: Preferences?,
        goals: UserGoals,
        nutritionStore: NutritionStore,
        logDate: Date
    ) -> [ShelfRecommendation] {
        _ = nutritionStore.changeCount
        guard let preferences else { return [] }

        let log = nutritionStore.fetchLog(for: logDate)
        let entries = log?.safeEntries ?? []
        let current = ShelfNutrition(
            calories: log?.totalCalories ?? 0,
            protein: log?.totalProtein ?? 0,
            fiber: summedMicronutrient("fiber", entries: entries),
            carbs: log?.totalCarbs ?? 0,
            fat: log?.totalFat ?? 0,
            sodium: summedMicronutrient("sodium", entries: entries)
        )
        let candidates = foods.map { food in
            ShelfFoodCandidate(
                id: food.id,
                name: food.name,
                baseQuantity: food.servingQuantity ?? 1,
                baseUnit: food.servingUnit ?? "serving",
                nutrition: ShelfNutrition(
                    calories: food.calories,
                    protein: food.protein,
                    fiber: normalizedMicronutrient("fiber", in: food.micronutrients),
                    carbs: food.carbs,
                    fat: food.fat,
                    sodium: normalizedMicronutrient("sodium", in: food.micronutrients)
                ),
                isOnShelf: food.isAvailableOnShelf(),
                isManuallyArchived: food.archivedAt != nil
            )
        }
        return ShelfRecommendationEngine.recommend(
            foods: candidates,
            current: current,
            goals: ShelfNutritionGoals(
                calories: goals.dailyCalories,
                protein: goals.dailyProtein,
                fiber: goals.target(for: KnownMicronutrients.fiber),
                carbs: goals.dailyCarbs,
                fat: goals.dailyFat,
                sodium: goals.target(for: KnownMicronutrients.sodium)
            ),
            configuration: configuration(preferences),
            rollingWeekContext: rollingWeekContext(nutritionStore: nutritionStore, logDate: logDate)
        )
    }

    static func configuration(_ preferences: Preferences) -> ShelfRecommendationConfiguration {
        var hardCaps: Set<ShelfNutrient> = []
        if preferences.shelfHardCapCalories { hardCaps.insert(.calories) }
        if preferences.shelfHardCapSodium { hardCaps.insert(.sodium) }

        return ShelfRecommendationConfiguration(
            enabled: preferences.shelfRecommendationsEnabled,
            suggestionCount: preferences.clampedShelfSuggestionCount,
            energyIntent: preferences.shelfEnergyIntent,
            nutritionEmphasis: preferences.shelfNutritionEmphasis,
            triggerFraction: preferences.shelfTriggerFraction,
            incompleteNutritionPolicy: preferences.shelfIncompleteNutritionPolicy,
            useRollingWeekContext: preferences.shelfUseRollingWeekContext,
            hardCaps: hardCaps,
            customPolicies: Dictionary(uniqueKeysWithValues: ShelfNutrient.allCases.map {
                ($0, preferences.shelfPolicy(for: $0))
            }),
            customStrengths: Dictionary(uniqueKeysWithValues: ShelfNutrient.allCases.map {
                ($0, preferences.shelfStrength(for: $0))
            })
        )
    }

    static func rollingWeekContext(nutritionStore: NutritionStore, logDate: Date) -> ShelfRollingWeekContext {
        let calendar = Calendar.current
        let selectedDay = calendar.startOfDay(for: logDate)
        let priorDayCalories = (1...6).reversed().map { daysAgo -> Double? in
            guard let date = calendar.date(byAdding: .day, value: -daysAgo, to: selectedDay),
                  let log = nutritionStore.fetchLog(for: date),
                  !log.safeEntries.isEmpty,
                  log.totalCalories > 0 else {
                return nil
            }
            return log.totalCalories
        }
        return ShelfRollingWeekContext(priorDayCalories: priorDayCalories)
    }

    static func summedMicronutrient(_ id: String, entries: [NutritionEntry]) -> Double {
        entries.reduce(0) { total, entry in
            total + (normalizedMicronutrient(id, in: entry.micronutrients) ?? 0)
        }
    }

    static func normalizedMicronutrient(
        _ id: String,
        in micronutrients: [String: MicronutrientValue]
    ) -> Double? {
        guard let value = KnownMicronutrients.value(in: micronutrients, forID: id) else { return nil }
        let unit = value.unit.lowercased()
        if id == "sodium", unit == "g" { return value.value * 1_000 }
        if id == "fiber", unit == "mg" { return value.value / 1_000 }
        return value.value
    }
}
