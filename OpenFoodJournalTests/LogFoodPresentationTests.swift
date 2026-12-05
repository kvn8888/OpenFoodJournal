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

    @Test("quantity buttons use the reviewed unit-specific increments", arguments: [
        ("g", 5.0), ("mL", 10.0), ("oz", 0.5), ("fl oz", 0.5),
        ("cup", 0.25), ("tbsp", 0.5), ("tsp", 0.5),
        ("serving", 1), ("slice", 1), ("piece", 1), ("scoop", 1),
        ("kg", 0.1), ("lb", 0.1)
    ])
    func quantitySteps(_ unit: String, _ expected: Double) {
        #expect(LogFoodPresentation.quantityStep(for: unit) == expected)
    }

    @Test("pinned unit labels remain short without changing identifiers")
    func pinnedUnitLabels() {
        #expect(LogFoodPresentation.shortUnitLabel("g", quantity: 1250) == "g")
        #expect(LogFoodPresentation.shortUnitLabel("mL", quantity: 250) == "mL")
        #expect(LogFoodPresentation.shortUnitLabel("cup", quantity: 2) == "cups")
        #expect(LogFoodPresentation.shortUnitLabel("slice", quantity: 1) == "slice")
        #expect(LogFoodPresentation.shortUnitLabel("fl oz", quantity: 12.75) == "fl oz")
    }

    @Test("optional unit descriptions decode old mappings and preserve conversion math")
    func unitDescriptions() throws {
        let legacy = try JSONDecoder().decode(ServingMapping.self, from: Data(
            #"{"from":{"value":1,"unit":"serving"},"to":{"value":2,"unit":"slice"}}"#.utf8
        ))
        #expect(legacy.to.unitDescription == nil)
        var described = legacy
        described.to.unitDescription = " 1/8 of cake "
        let restored = try JSONDecoder().decode(ServingMapping.self, from: JSONEncoder().encode(described))
        #expect(restored == described)
        #expect(LogFoodPresentation.unitDescription("slice", mappings: [restored]) == "1/8 of cake")
        #expect(LogFoodPresentation.unitDescription("serving", mappings: [restored]) == nil)
        let before = ServingConverter(calories: 330, protein: 5, carbs: 9, fat: 30,
                                      quantity: 1, unit: "serving", serving: nil, mappings: [legacy])
        let after = ServingConverter(calories: 330, protein: 5, carbs: 9, fat: 30,
                                     quantity: 1, unit: "serving", serving: nil, mappings: [restored])
        #expect(before.conversionFactor(for: "slice") == after.conversionFactor(for: "slice"))
        #expect(after.conversionFactor(for: "slice") == 2)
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
        #expect(LogFoodPresentation.incrementedQuantity(12.75, unit: "fl oz") == 13.25)
        #expect(LogFoodPresentation.decrementedQuantity(3, unit: "g") == 0)
        #expect(LogFoodPresentation.incrementedQuantity(240, unit: "mL") == 250)
    }

    @Test("Every goal bar uses the entire goal or the entire projected day", arguments: [
        (0.0, 25.0, 100.0, 0.0, 0.25, 0.0, 0.0),   // nothing logged yet
        (25, 25, 100, 0.25, 0.25, 0, 0),          // partially logged
        (75, 25, 100, 0.75, 0.25, 0, 0),          // precisely at target
        (75, 50, 100, 0.6, 0.2, 0.2, 0),          // this item crosses target
        (150, 50, 100, 0.5, 0, 0.5, 0.25),       // already above target
        (25, 75, 0, 0.25, 0.75, 0, 0),           // no goal, all intake
        (0, 0, 0, 0, 0, 0, 0),                    // empty day, no goal
        (20, 0, 100, 0.2, 0, 0, 0)                // no added portion
    ])
    func goalSegments(_ earlier: Double, _ food: Double, _ goal: Double,
                      _ logged: Double, _ added: Double, _ over: Double, _ loggedOver: Double) {
        let segments = LogFoodGoalSegments(logged: earlier, added: food, goal: goal)
        #expect(segments.logged == logged)
        #expect(segments.added == added)
        #expect(segments.over == over)
        #expect(segments.loggedOver == loggedOver)
        #expect(segments.logged + segments.added + segments.over <= 1.000_001)
    }

    @Test("Invalid values cannot produce negative or nonfinite layout fractions")
    func invalidGoalSegments() {
        for segments in [
            LogFoodGoalSegments(logged: -.infinity, added: .nan, goal: 50),
            LogFoodGoalSegments(logged: -10, added: -5, goal: -30),
            LogFoodGoalSegments(logged: 10, added: 20, goal: .nan)
        ] {
            let widths = [segments.logged, segments.added, segments.over, segments.loggedOver]
            #expect(widths.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 })
        }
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
