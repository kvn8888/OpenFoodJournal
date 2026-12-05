// OpenFoodJournal — inline Saved Food edit contracts
import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct LogFoodEditDraftTests {
    private func fixtureFood() -> SavedFood {
        SavedFood(
            name: "Fixture bread", brand: "Test brand", emoji: "🍞",
            calories: 190.123456, protein: 10.123456, carbs: 28.2, fat: 4.3,
            micronutrients: [
                "Sodium": .init(value: 120, unit: "mg"),
                "iron": .init(value: 0.00012345, unit: "mg")
            ],
            servingSize: "2 slices (56 g)", servingsPerContainer: 8,
            serving: .mass(grams: 56), servingQuantity: 2, servingUnit: "slice",
            servingMappings: [
                .init(from: .init(value: 1, unit: "slice", unitDescription: "1/8 of loaf"),
                      to: .init(value: 28, unit: "g")),
                .init(from: .init(value: 1, unit: "slice"), to: .init(value: 2, unit: "piece"))
            ],
            isOnShelf: true
        )
    }

    private func container() throws -> ModelContainer {
        try ModelContainer(
            for: DailyLog.self, NutritionEntry.self, SavedFood.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
    }

    @Test func stagingAndDiscardNeverMutateTheSavedFood() throws {
        let food = fixtureFood()
        let original = LogFoodEditedValues(food: food)
        let draft = LogFoodEditDraft(food: food)
        #expect(!draft.hasChanges)
        #expect(draft.canSave)
        #expect(!draft.availableMicronutrients.contains(where: { $0.id == "sodium" }))

        draft.name = "Edited bread"
        draft.calories = "210"
        draft.removeMicronutrient("Sodium")
        draft.mappings[0].toAmount = "30"
        draft.removeMapping(draft.mappings[1].id)
        #expect(draft.hasChanges)
        #expect(draft.canSave)
        #expect(LogFoodEditedValues(food: food) == original)

        // Discard is simply a fresh session; the original model never changed.
        let fresh = LogFoodEditDraft(food: food)
        #expect(!fresh.hasChanges)
        #expect(fresh.editedValues == original)
    }

    @Test func validSaveUsesPerServingValuesAndPropagatesOnlyMappings() throws {
        let container = try container()
        let context = container.mainContext
        let store = NutritionStore(modelContext: context)
        let food = fixtureFood()
        context.insert(food)
        let linked = food.toNutritionEntry(mealType: .lunch)
        #expect(store.log(linked, to: Date()))
        let priorLoggedCalories = linked.calories
        let priorLoggedMicros = linked.micronutrients
        let priorLastUsed = food.lastUsedAt
        let unrelatedMapping = ServingMapping(from: .init(value: 1, unit: "cup"), to: .init(value: 250, unit: "mL"))
        let unrelated = NutritionEntry(name: "Other food", calories: 100, protein: 1, carbs: 1, fat: 1,
                                       servingMappings: [unrelatedMapping], savedFoodID: UUID())
        #expect(store.log(unrelated, to: Date()))

        let draft = LogFoodEditDraft(food: food)
        draft.name = "  Revised bread "
        draft.brand = " "
        draft.calories = "230.125"
        draft.protein = "12,5"
        draft.carbs = "30"
        draft.fat = "7"
        draft.servingSize = "2 slices"
        let potassium = try #require(KnownMicronutrients.find("potassium"))
        draft.addMicronutrient(potassium)
        draft.micronutrientValues[potassium.id] = "42"
        draft.removeMicronutrient("Sodium")
        draft.mappings[0].toAmount = "30"
        draft.removeMapping(draft.mappings[1].id)
        let customMapping = ServingMapping(
            from: .init(value: 1, unit: "slice"),
            to: .init(value: 0.5, unit: "portion", unitDescription: "Half of this custom portion")
        )
        draft.addMapping(customMapping)
        #expect(draft.mappingUnits.contains("portion"))
        #expect(draft.canSave)
        #expect(draft.save(to: food, store: store))

        #expect(food.name == "Revised bread")
        #expect(food.brand == nil)
        #expect(food.calories == 230.125)
        #expect(food.protein == 12.5)
        #expect(food.carbs == 30)
        #expect(food.fat == 7)
        #expect(food.servingSize == "2 slices")
        #expect(food.servingQuantity == 2)  // not the open logging quantity
        #expect(food.servingUnit == "slice")
        #expect(food.serving == .mass(grams: 56))
        #expect(food.micronutrients["Sodium"] == nil)
        #expect(food.micronutrients[potassium.id] == .init(value: 42, unit: potassium.unit))
        #expect(food.micronutrients["iron"]?.value == 0.00012345) // unchanged precise value
        #expect(food.servingMappings.count == 2)
        #expect(food.servingMappings[0].to.value == 30)
        #expect(food.servingMappings[0].from.unitDescription == "1/8 of loaf")
        #expect(food.servingMappings[1] == customMapping)
        #expect(food.isOnShelf)
        #expect(food.lastUsedAt == priorLastUsed)
        #expect(food.servingsPerContainer == 8)
        #expect(food.emoji == "🍞")

        // Mappings still propagate to linked entries exactly as before, but
        // earlier logged nutrition snapshots and unrelated entries stay intact.
        #expect(linked.servingMappings == food.servingMappings)
        #expect(linked.calories == priorLoggedCalories)
        #expect(linked.micronutrients == priorLoggedMicros)
        #expect(unrelated.servingMappings == [unrelatedMapping])

        let descriptor = FetchDescriptor<SavedFood>()
        let reloaded = try #require(ModelContext(container).fetch(descriptor).first)
        #expect(LogFoodEditedValues(food: reloaded) == LogFoodEditedValues(food: food))
    }

    @Test func nameOnlyEditPreservesStoredPrecisionAndMappingDescription() throws {
        let container = try container()
        let food = fixtureFood()
        let context = container.mainContext
        context.insert(food)
        try context.save()
        let store = NutritionStore(modelContext: context)
        let original = LogFoodEditedValues(food: food)
        let draft = LogFoodEditDraft(food: food)
        draft.name = "New display name"
        #expect(draft.save(to: food, store: store))
        var expected = original
        expected.name = "New display name"
        #expect(LogFoodEditedValues(food: food) == expected)
    }

    @Test func invalidTextOrMappingDoesNotPartiallySave() throws {
        let container = try container()
        let food = fixtureFood()
        let context = container.mainContext
        context.insert(food)
        try context.save()
        let store = NutritionStore(modelContext: context)
        let original = LogFoodEditedValues(food: food)
        let draft = LogFoodEditDraft(food: food)
        draft.name = "Attempted edit"
        draft.mappings[0].toAmount = "0"
        #expect(!draft.canSave)
        #expect(!draft.save(to: food, store: store))
        #expect(LogFoodEditedValues(food: food) == original)

        draft.mappings[0].toAmount = "30"
        draft.protein = "not a number"
        #expect(!draft.canSave)
        #expect(!draft.save(to: food, store: store))
        #expect(LogFoodEditedValues(food: food) == original)

        draft.protein = "10"
        draft.micronutrientUnits["iron"] = ""
        #expect(!draft.canSave)
        #expect(!draft.save(to: food, store: store))
        #expect(LogFoodEditedValues(food: food) == original)
    }
}
