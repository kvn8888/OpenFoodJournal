// OpenFoodJournal — Log Food presentation contracts
// AGPL-3.0 License

import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct LogFoodPresentationTests {
    private var converter: ServingConverter {
        ServingConverter(
            calories: 330,
            protein: 5,
            carbs: 9,
            fat: 30,
            quantity: 1,
            unit: "serving",
            serving: .mass(grams: 60),
            mappings: [
                ServingMapping(
                    from: ServingAmount(value: 1, unit: "cup"),
                    to: ServingAmount(value: 240, unit: "g")
                ),
            ]
        )
    }

    @Test("quantity units keep the food baseline first, then common cup and gram controls")
    func unitOrdering() {
        let ordered = LogFoodPresentation.orderedUnits(
            ["tbsp", "g", "cup", "serving"],
            baseUnit: "serving"
        )

        #expect(ordered == ["serving", "cup", "g", "tbsp"])
    }

    @Test("unit labels are readable without changing stored unit identifiers")
    func unitLabels() {
        #expect(LogFoodPresentation.unitPickerLabel("serving") == "servings")
        #expect(LogFoodPresentation.unitPickerLabel("cup") == "cups")
        #expect(LogFoodPresentation.unitPickerLabel("g") == "grams")
        #expect(LogFoodPresentation.unitLabel("serving", quantity: 1) == "serving")
        #expect(LogFoodPresentation.unitLabel("serving", quantity: 2) == "servings")
        #expect(LogFoodPresentation.unitLabel("g", quantity: 1) == "g")
    }

    @Test("quantity selector converts values without changing the represented food amount")
    func quantityConversion() throws {
        let grams = LogFoodPresentation.convertedAmount(
            1,
            from: "serving",
            to: "g",
            using: converter
        )
        #expect(grams == 60)

        let servings = LogFoodPresentation.convertedQuantity(
            120,
            from: "g",
            to: "serving",
            using: converter
        )
        #expect(servings == 2)
    }

    @Test("quantity buttons use practical deterministic increments")
    func quantitySteps() {
        #expect(LogFoodPresentation.quantityStep(for: "serving") == 1)
        #expect(LogFoodPresentation.quantityStep(for: "cup") == 0.25)
        #expect(LogFoodPresentation.quantityStep(for: "g") == 1)
        #expect(LogFoodPresentation.quantityStep(for: "kg") == 0.1)
    }

    @Test("quantity buttons increment and decrement through zero")
    func quantityAdjustments() {
        #expect(
            LogFoodPresentation.incrementedQuantity(1, unit: "serving") == 2
        )
        #expect(
            LogFoodPresentation.decrementedQuantity(1, unit: "serving") == 0
        )
        #expect(
            LogFoodPresentation.decrementedQuantity(1, unit: "cup") == 0.75
        )
        #expect(
            LogFoodPresentation.decrementedQuantity(0, unit: "serving") == 0
        )
    }

    @Test("Day bar fractions use the entire goal or the entire projected day", arguments: [
        (0.0, 25.0, 100.0, 0.0, 0.25, 0.0),
        (25, 25, 100, 0.25, 0.25, 0),
        (75, 25, 100, 0.75, 0.25, 0),
        (75, 50, 100, 0.6, 0.2, 0.2),
        (150, 50, 100, 0.5, 0, 0.5),
        (0, 0, 0, 0, 0, 0)
    ])
    func calorieSegments(_ earlier: Double, _ food: Double, _ goal: Double,
                         _ logged: Double, _ added: Double, _ over: Double) {
        let segments = LogFoodCalorieSegments(logged: earlier, added: food, goal: goal)
        #expect(segments.logged == logged)
        #expect(segments.added == added)
        #expect(segments.over == over)
    }

    @Test func addingWeightFromTheMenuSelectsItAndPreservesThePortion() throws {
        let container = try ModelContainer(for: SavedFood.self, NutritionEntry.self, DailyLog.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let store = NutritionStore(modelContext: container.mainContext)
        let food = SavedFood(name: "Milk", calories: 240, protein: 10, carbs: 32, fat: 8,
                             servingQuantity: 1, servingUnit: "cup")
        let carton = ServingMapping(from: .init(value: 1, unit: "cup"), to: .init(value: 0.25, unit: "carton"))
        food.servingMappings = [carton]
        #expect(store.addSavedFood(food))
        let weight = ServingMapping(from: .init(value: 1, unit: "cup"), to: .init(value: 247, unit: "g"))
        #expect(!ServingConverter(food: food).availableUnits.contains("oz"))
        let result = LogFoodPresentation.addUnit(weight, to: food, store: store, quantity: 2, unit: "cup")
        #expect(result.unit == "g")
        #expect(result.quantity == 494)
        #expect(food.servingMappings == [carton, weight])
        let converter = ServingConverter(food: food)
        #expect(converter.availableUnits.contains("oz"))
        #expect(converter.scaledCalories(quantity: result.quantity, unit: result.unit) == 480)
    }

    @Test("macro calorie shares use Atwater factors and stay bounded")
    func macroCalorieShares() {
        #expect(
            LogFoodPresentation.calorieShare(
                grams: 30,
                caloriesPerGram: 9,
                totalCalories: 330
            ) == 270.0 / 330.0
        )
        #expect(
            LogFoodPresentation.calorieShare(
                grams: 100,
                caloriesPerGram: 9,
                totalCalories: 100
            ) == 1
        )
        #expect(
            LogFoodPresentation.calorieShare(
                grams: 10,
                caloriesPerGram: 4,
                totalCalories: 0
            ) == 0
        )
    }

    @Test("micronutrients follow the reviewed summary order before other nutrients")
    func micronutrientOrdering() {
        let ordered = LogFoodPresentation.orderedMicronutrientKeys([
            "vitamin_c",
            "fiber",
            "sodium",
            "saturated_fat",
        ])

        #expect(ordered == ["saturated_fat", "sodium", "fiber", "vitamin_c"])
    }

    @Test("scaled micronutrients use the same serving factor as macros")
    func micronutrientScaling() {
        let values = converter.scaledMicronutrients(
            ["sodium": MicronutrientValue(value: 340, unit: "mg")],
            quantity: 120,
            unit: "g"
        )

        #expect(values["sodium"]?.value == 680)
        #expect(values["sodium"]?.unit == "mg")
    }
}
