#if PREVIEW
import Foundation
import SwiftData

@MainActor
enum PreviewSampleJournal {
    // Reserved IDs let HealthKit identify these entries even after a restart or backup restore.
    private static let entryPrefix = "1D7F0F10-180D-4971-B70A-"

    static func isSampleEntry(_ id: UUID) -> Bool {
        id.uuidString.hasPrefix(entryPrefix)
    }

    static func isEmpty(_ context: ModelContext) throws -> Bool {
        func contains<T: PersistentModel>(_ type: T.Type, where predicate: Predicate<T>? = nil) throws -> Bool {
            var descriptor = FetchDescriptor<T>(predicate: predicate)
            descriptor.fetchLimit = 1
            return try !context.fetch(descriptor).isEmpty
        }

        // Empty day shells and preference rows can exist on a new installation.
        return try !contains(NutritionEntry.self) && !contains(SavedFood.self)
            && !contains(TrackedContainer.self) && !contains(ChatMessage.self)
            && !contains(DailyLog.self, where: #Predicate { $0.notes != nil && $0.notes != "" })
    }

    /// Returns false when existing content made the seed ineligible.
    @discardableResult
    static func addIfEmpty(to main: ModelContext, now: Date = .now, calendar: Calendar = .current) throws -> Bool {
        guard try isEmpty(main) else { return false }
        // Save once. If anything fails, discarding this context preserves unrelated edits.
        let context = ModelContext(main.container)
        context.autosaveEnabled = false
        guard try isEmpty(context) else { return false }

        struct Meal {
            let food: SavedFood
            let type: MealType
            let hour: Int
        }
        func food(_ name: String, _ calories: Double, _ protein: Double, _ carbs: Double,
                  _ fat: Double, sodium: Double, fiber: Double) -> SavedFood {
            SavedFood(name: name, brand: "Sample Kitchen", createdAt: now, calories: calories, protein: protein,
                      carbs: carbs, fat: fat, micronutrients: [
                        "sodium": MicronutrientValue(value: sodium, unit: "mg"),
                        "fiber": MicronutrientValue(value: fiber, unit: "g")
                      ], servingSize: "1 serving", servingQuantity: 1, servingUnit: "serving")
        }
        let meals = [
            Meal(food: food("Berry overnight oats", 365, 15, 56, 9, sodium: 105, fiber: 8), type: .breakfast, hour: 8),
            Meal(food: food("Lemon lentil bowl", 470, 21, 65, 14, sodium: 590, fiber: 13), type: .lunch, hour: 12),
            Meal(food: food("Roast chicken and rice", 610, 43, 69, 18, sodium: 720, fiber: 5), type: .dinner, hour: 18),
            Meal(food: food("Apple with peanut butter", 210, 5, 28, 9, sodium: 80, fiber: 5), type: .snack, hour: 15)
        ]
        for meal in meals { context.insert(meal.food) }

        // Reuse any empty day rows created by navigation.
        let existing = JournalDayData.preferredLogs(from: try context.fetch(FetchDescriptor<DailyLog>()), calendar: calendar)
        let today = calendar.startOfDay(for: now)
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let log = existing[day] ?? DailyLog(date: day, calendar: calendar)
            if existing[day] == nil { context.insert(log) }
            for (index, meal) in meals.enumerated() where index < 3 || offset.isMultiple(of: 2) {
                let time = calendar.date(bySettingHour: meal.hour, minute: 0, second: 0, of: day) ?? day
                // Keep today's journal realistic when a tester seeds early in the day.
                if time > now && index > 0 { continue }
                let portions = [1.0, 1.25, 0.75][(offset + index) % 3]
                let f = meal.food
                let suffix = String(format: "%012d", offset * meals.count + index)
                guard let id = UUID(uuidString: entryPrefix + suffix) else { preconditionFailure("Invalid sample UUID") }
                let entry = NutritionEntry(id: id, timestamp: min(time, now), name: f.name, mealType: meal.type,
                                           calories: f.calories * portions, protein: f.protein * portions,
                                           carbs: f.carbs * portions, fat: f.fat * portions,
                                           micronutrients: f.micronutrients.mapValues { .init(value: $0.value * portions, unit: $0.unit) },
                                           servingSize: f.servingSize, brand: f.brand, servingCount: portions,
                                           servingQuantity: 1, servingUnit: "serving", savedFoodID: f.id)
                context.insert(entry)
                entry.dailyLog = log
            }
        }
        try context.save()
        return true
    }
}
#endif
