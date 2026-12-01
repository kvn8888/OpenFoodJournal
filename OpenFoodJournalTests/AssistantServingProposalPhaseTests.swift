// OpenFoodJournal — Staged serving proposals and write recovery
import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantServingProposalPhaseTests {
    private func mapping(_ amount: Double, _ unit: String, _ target: Double, _ targetUnit: String) -> ServingMapping {
        .init(from: .init(value: amount, unit: unit), to: .init(value: target, unit: targetUnit))
    }

    @Test func numericNoiseKeepsOldLabelButIntentionalOnePercentChangeRebuildsIt() throws {
        let existing = AssistantServingMetadata(
            description: "0.3 slice (30 g)", quantity: 0.3, unit: "slice",
            serving: .mass(grams: 30), mappings: [mapping(1, "slice", 100, "g")]
        )
        let noisy = try AssistantServingValidation.proposal(.object([
            "serving_quantity": .number(0.1 + 0.2),
        ]), fallback: existing)
        #expect(noisy.description == existing.description)
        #expect(noisy.mappings == existing.mappings)
        #expect(abs((noisy.serving?.grams ?? 0) - 30) < 0.000_001)

        let intentional = try AssistantServingValidation.proposal(.object([
            "serving_quantity": .number(0.303),
        ]), fallback: existing)
        #expect(intentional.description != existing.description)
        #expect(intentional.quantity == 0.303)
        #expect(intentional.mappings == existing.mappings)
        #expect(abs((intentional.serving?.grams ?? 0) - 30.3) < 0.000_001)
    }

    @Test func explicitWeightCorrectionChangesOnlyDirectEquivalence() throws {
        let old = mapping(1, "slice", 28, "g")
        let unrelated = mapping(2, "piece", 1, "slice")
        let fallback = AssistantServingMetadata(
            description: "1 slice (28 g)", quantity: 1, unit: "slice",
            serving: .mass(grams: 28), mappings: [old, unrelated]
        )
        let result = try AssistantServingValidation.proposal(.object([
            "serving_weight_grams": .number(30),
            "serving_grams_source": .string("Synthetic corrected label"),
        ]), fallback: fallback)
        #expect(result.serving?.grams == 30)
        #expect(result.description != fallback.description)
        #expect(result.mappings == [unrelated, mapping(1, "slice", 30, "g")])
        #expect(try AssistantServingValidation.factors(for: result)["piece"] == 2)
    }

    @Test func absentStructuredChangePreservesEvenIncompleteLegacyValues() throws {
        let fallback = AssistantServingMetadata(
            description: "Legacy serving", quantity: nil, unit: nil, serving: nil,
            mappings: [mapping(1, "oz", 100, "g")]
        )
        #expect(try AssistantServingValidation.proposal(.object(["name": .string("New name")]), fallback: fallback) == fallback)
        let labelOnly = try AssistantServingValidation.proposal(.object([
            "serving_description": .string("Display text only")
        ]), fallback: fallback)
        var expected = fallback
        expected.description = "Display text only"
        #expect(labelOnly == expected)
    }

    private func food() -> SavedFood {
        let result = SavedFood(
            name: "Before", brand: "Original", emoji: "🍞",
            calories: 100, protein: 5, carbs: 15, fat: 2,
            micronutrients: ["iron": .init(value: 4, unit: "mg"), "sodium": .init(value: 120, unit: "mg")],
            servingSize: "1 slice (28 g)", servingsPerContainer: 10,
            serving: .mass(grams: 28), servingQuantity: 1, servingUnit: "slice",
            servingMappings: [mapping(1, "slice", 28, "g"), mapping(2, "piece", 1, "slice")],
            archivedAt: Date(timeIntervalSince1970: 123), isOnShelf: true
        )
        result.lastUsedAt = Date(timeIntervalSince1970: 456)
        return result
    }

    private func proposedArgs(_ food: SavedFood) -> JSONValue {
        .object([
            "food_id": .string(food.id.uuidString),
            "name": .string("After"), "brand": .string("New brand"),
            "calories": .number(200), "protein": .number(10), "carbs": .number(30), "fat": .number(4),
            "serving_quantity": .number(4), "serving_unit": .string("pieces"),
            "serving_description": .string("4 pieces (56 g)"),
            "micronutrients": .array([.object([
                "name": .string("Iron"), "value": .number(8), "unit": .string("mg")
            ])]),
            "remove_micronutrients": .array([.string("sodium")]),
        ])
    }

    @Test func failedSaveRestoresEveryEditableFieldAndReportsFailedTool() async throws {
        let harness = try ChatTestHarness()
        let food = food()
        harness.context.insert(food)
        try harness.context.save()
        let before = SavedFoodEditState(food: food)
        let id = food.id
        let archive = food.archivedAt
        let lastUsed = food.lastUsedAt
        var attempts = 0
        harness.nutritionStore.savedFoodEditSaveHandler = { _ in
            attempts += 1
            // The entire value is staged at the save boundary, not partially
            // applied while validation/approval is still underway.
            #expect(food.name == "After")
            #expect(food.brand == "New brand")
            #expect(food.calories == 200)
            #expect(food.protein == 10)
            #expect(food.carbs == 30)
            #expect(food.fat == 4)
            #expect(food.micronutrients["iron"]?.value == 8)
            #expect(food.micronutrients["sodium"] == nil)
            #expect(food.servingQuantity == 4)
            #expect(food.servingUnit == "piece")
            #expect(food.serving?.grams == 56)
            #expect(food.servingSize == "4 pieces (56 g)")
            #expect(food.servingMappings.count == 3)
            #expect(food.servingMappings.last == self.mapping(4, "piece", 56, "g"))
            throw CocoaError(.fileWriteUnknown)
        }
        let record = try #require(await harness.runTool("update_food", args: proposedArgs(food)))
        #expect(record.status == .failed)
        #expect(JSONValue.parse(record.resultJSON)?["error"]?.stringValue == "The saved food changes could not be saved.")
        #expect(attempts == 1)
        #expect(harness.permissions.requests.count == 1)

        #expect(SavedFoodEditState(food: food) == before)
        #expect(food.id == id)
        #expect(food.emoji == "🍞")
        #expect(food.servingsPerContainer == 10)
        #expect(food.archivedAt == archive)
        #expect(food.lastUsedAt == lastUsed)
        #expect(food.isOnShelf)
        let persisted = try #require(ModelContext(harness.context.container).fetch(FetchDescriptor<SavedFood>()).first)
        #expect(SavedFoodEditState(food: persisted) == before)
    }

    @Test func deniedEditDoesNotReachPersistenceOrMutateTheDraftSource() async throws {
        let harness = try ChatTestHarness()
        let food = food()
        harness.context.insert(food)
        try harness.context.save()
        let before = SavedFoodEditState(food: food)
        var attempts = 0
        harness.nutritionStore.savedFoodEditSaveHandler = { _ in
            attempts += 1
        }
        let record = try #require(await harness.runTool("update_food", args: proposedArgs(food), permission: .denied))
        #expect(record.status == .denied)
        #expect(harness.permissions.requests.count == 1)
        #expect(attempts == 0)
        #expect(SavedFoodEditState(food: food) == before)
    }
}
