import Foundation
import Testing
import UIKit
@testable import OpenFoodJournal

@MainActor
struct ContainerFoodLinkTests {
    private func food() -> SavedFood {
        let food = SavedFood(name: "Cashews", calories: 160, protein: 5, carbs: 9, fat: 13)
        food.brand = "Test brand"
        food.micronutrients = ["magnesium": .init(value: 80, unit: "mg")]
        food.generatedIconImageData = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        return food
    }

    @Test func completedContainerRetainsFoodBankIDAndResolvesItsIcon() throws {
        let source = food()
        let container = TrackedContainer.from(source, startWeight: 300, gramsPerServing: 30)
        container.finalWeight = 240
        let entry = try #require(container.toNutritionEntry(mealType: .lunch))
        #expect(entry.savedFoodID == source.id)
        #expect(entry.calories == 320)
        #expect(entry.protein == 10)
        #expect(entry.micronutrients["magnesium"]?.value == 160)
        let duplicateName = food()
        let resolved = JournalFoodImageLookup.food(in: [duplicateName, source], entryID: entry.id, savedFoodID: entry.savedFoodID)
        #expect(resolved?.id == source.id)
        let imageBytes = try #require(resolved?.generatedIconImageData)
        #expect(UIImage(data: imageBytes) != nil)
    }

    @Test func sourceEditsDoNotChangeSnapshotNutritionButKeepIconLink() throws {
        let source = food()
        let container = TrackedContainer.from(source, startWeight: 300, gramsPerServing: 30)
        source.name = "Renamed Cashews"
        source.calories = 999
        source.archivedAt = .now
        container.finalWeight = 270
        let entry = try #require(container.toNutritionEntry())
        #expect(entry.name == "Cashews")
        #expect(entry.calories == 160)
        #expect(entry.savedFoodID == source.id)
        #expect(JournalFoodImageLookup.food(in: [source], entryID: entry.id, savedFoodID: entry.savedFoodID)?.id == source.id)
    }

    @Test func legacyUnlinkedContainerDoesNotGuessFromFoodName() throws {
        let source = food()
        let container = TrackedContainer.from(source, startWeight: 300, gramsPerServing: 30)
        container.savedFoodID = nil
        container.finalWeight = 270
        let entry = try #require(container.toNutritionEntry())
        #expect(entry.savedFoodID == nil)
        #expect(JournalFoodImageLookup.food(in: [source], entryID: entry.id, savedFoodID: nil) == nil)
    }

    @Test func tareLoggingStillPreservesTheSameFoodBankLink() throws {
        let source = food()
        let plan = TareFoodLogPlan(emptyContainerWeight: 100, loadedGrossWeight: 160, foodWeight: 60, gramsPerServing: 30)
        let entry = plan.makeNutritionEntry(from: source, mealType: .lunch)
        #expect(entry.savedFoodID == source.id)
        #expect(entry.calories == 320)
        #expect(JournalFoodImageLookup.food(in: [source], entryID: entry.id, savedFoodID: entry.savedFoodID)?.id == source.id)
    }
}

@MainActor
struct FoodRowPresentationTests {
    @Test func completedRowShowsConsumedSnapshotNotCurrentFood() throws {
        let food = SavedFood(name: "Cashews", brand: "Original brand",
                             calories: 160, protein: 5, carbs: 9, fat: 13)
        let container = TrackedContainer.from(food, startWeight: 300, gramsPerServing: 30)
        container.finalWeight = 240
        food.name = "Renamed"
        food.brand = "Renamed brand"
        food.calories = 999
        food.protein = 99
        let summary = FoodRowPresentation(container: container)
        #expect(summary.name == "Cashews")
        #expect(summary.brand == "Original brand")
        #expect(summary.detail == "Consumed 60 g")
        #expect(!summary.isOnShelf)
        #expect(summary.kind == nil)
        let nutrition = try #require(summary.nutrition)
        #expect(nutrition.calories == 320)
        #expect(nutrition.protein == 10)
        #expect(nutrition.carbs == 18)
        #expect(nutrition.fat == 26)
    }

    @Test func unmeasuredActiveRowHasNoConsumedNutrition() {
        let food = SavedFood(name: "Cashews", calories: 160, protein: 5, carbs: 9, fat: 13)
        let container = TrackedContainer.from(food, startWeight: 300, gramsPerServing: 30)
        let summary = FoodRowPresentation(container: container, now: container.startDate)
        #expect(summary.detail == "Start: 300 g · Started today")
        #expect(summary.nutrition == nil)
    }

    @Test func unlinkedCompletedRecordStillDisplaysMeasuredWeightWithoutFabricatingInvalidNutrition() {
        let food = SavedFood(name: "Cashews", calories: 160, protein: 5, carbs: 9, fat: 13)
        let container = TrackedContainer.from(food, startWeight: 300, gramsPerServing: 30)
        container.finalWeight = 240
        container.savedFoodID = nil
        container.gramsPerServing = 0
        let summary = FoodRowPresentation(container: container)
        #expect(summary.name == "Cashews")
        #expect(summary.detail == "Consumed 60 g")
        #expect(summary.nutrition == nil)
    }

    @Test func savedFoodAdapterPreservesServingAndShelfDetails() {
        let food = SavedFood(name: "Cashews", calories: 160, protein: 5, carbs: 9, fat: 13)
        food.serving = .mass(grams: 30)
        food.servingSize = "1 serving (30 g)"
        food.isOnShelf = true
        let summary = FoodRowPresentation(food: food)
        #expect(summary.detail == "1 serving (30 g)")
        #expect(summary.isOnShelf)
        #expect(summary.kind == food.kind)
        #expect(summary.nutrition?.calories == food.calories)
    }
}

@MainActor
struct ContainerStartPresentationTests {
    @Test func headerUsesSavedFoodIdentityAndServingCaloriesWithoutShelfOrServingCaption() throws {
        let food = SavedFood(name: "Key lime pie", brand: "Bakery",
                             calories: 360, protein: 5, carbs: 40, fat: 20,
                             servingSize: "100 g", serving: .mass(grams: 100),
                             servingQuantity: 1, servingUnit: "serving", isOnShelf: true)
        let summary = FoodRowPresentation(trackingFood: food)
        #expect(summary.name == "Key lime pie")
        #expect(summary.brand == "Bakery")
        #expect(summary.detail == nil)
        #expect(!summary.isOnShelf)
        #expect(summary.nutrition?.calories == 360)
        #expect(ContainerServingWeight.grams(for: food) == 100)
    }

    @Test func fullServingBasisUsesExistingConversionRatio() {
        let food = SavedFood(name: "Sample", calories: 320, protein: 10, carbs: 18, fat: 26,
                             servingQuantity: 2, servingUnit: "serving",
                             servingMappings: [.init(from: .init(value: 1, unit: "serving"),
                                                     to: .init(value: 30, unit: "g"))])
        #expect(ContainerServingWeight.grams(for: food) == 60)
    }

    @Test func unknownMassIsNotGuessed() {
        let food = SavedFood(name: "Sample", calories: 120, protein: 2, carbs: 20, fat: 1,
                             serving: .volume(ml: 100), servingQuantity: 1, servingUnit: "serving")
        #expect(ContainerServingWeight.grams(for: food) == nil)
        food.servingQuantity = 0
        #expect(ContainerServingWeight.grams(for: food) == nil)
    }
}
