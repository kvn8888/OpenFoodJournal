import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantServingValidationTests {
    private func draft(_ fields: [String: JSONValue]) -> JSONValue {
        let baseline: [String: JSONValue] = [
            "name": .string("Synthetic food"), "calories": .number(100),
            "protein": .number(5), "carbs": .number(15), "fat": .number(2),
        ]
        return .object(baseline.merging(fields) { _, new in new })
    }

    @Test func invalidProposalsIdentifyTheirField() throws {
        let cases: [([String: JSONValue], String)] = [
            (["serving_quantity": .number(0)], "serving_quantity"),
            (["serving_quantity": .number(-1)], "serving_quantity"),
            (["serving_quantity": .number(.infinity)], "serving_quantity"),
            (["serving_quantity": .string("nan")], "serving_quantity"),
            (["serving_unit": .string("  ")], "serving_unit"),
            (["serving_grams": .number(-5)], "serving_grams"),
            (["serving_grams": .string("bad")], "serving_grams"),
            (["serving_quantity": .number(100), "serving_unit": .string("grams"),
              "serving_grams": .number(50)], "serving_grams"),
            (["serving_quantity": .number(1), "serving_unit": .string("oz"),
              "serving_grams": .number(100)], "serving_grams"),
            (["serving_description": .string("2 slices = 40 g"), "serving_quantity": .number(1)],
             "serving_quantity"),
            (["serving_description": .string("1 serving = 42 grams"), "serving_grams": .number(20)],
             "serving_grams"),
            (["serving_quantity": .number(1), "serving_unit": .string("cup"), "serving_grams": .number(50)],
             "serving_grams_source"),
        ]
        for (fields, expectedField) in cases {
            do {
                _ = try AssistantServingValidation.proposal(draft(fields))
                Issue.record("Invalid serving unexpectedly passed: \(expectedField)")
            } catch let error as AssistantServingError {
                #expect(error.field == expectedField)
                #expect(!error.reason.isEmpty)
            }
        }
    }

    @Test func canonicalMassAndEvidenceBasedMappingsValidate() throws {
        let mass = try AssistantServingValidation.proposal(draft([
            "serving_quantity": .number(1), "serving_unit": .string("ounce"),
            "serving_grams": .number(28), "serving_description": .string("28 g"),
        ]))
        #expect(mass.unit == "oz")
        #expect(mass.serving?.grams == 28.3495)
        #expect(mass.mappings.isEmpty)

        let slices = try AssistantServingValidation.proposal(draft([
            "serving_quantity": .number(2), "serving_unit": .string("slice"),
            "serving_grams": .number(56), "serving_grams_source": .string("Synthetic package label"),
        ]))
        #expect(slices.mappings == [.init(from: .init(value: 2, unit: "slice"), to: .init(value: 56, unit: "g"))])
        #expect(try AssistantServingValidation.factors(for: slices)["g"] == 28)

        let liquid = try AssistantServingValidation.proposal(draft([
            "serving_description": .string("1 cup (180 g)"),
        ]))
        #expect(liquid.serving?.grams == 180)
        #expect(liquid.serving?.ml == ServingSize.volumeConversions["cup"])

        let volumeOnly = try AssistantServingValidation.proposal(draft([
            "serving_description": .string("100 mL"), "serving_grams": .null,
        ]))
        #expect(volumeOnly.serving?.grams == nil)
        #expect(volumeOnly.serving?.ml == 100)
        #expect(volumeOnly.mappings.isEmpty)
        let unknown = try AssistantServingValidation.proposal(draft([
            "serving_description": .string("3 pieces from a 200 g bag"),
        ]))
        #expect(unknown.serving == nil)
        #expect(unknown.mappings.isEmpty)
    }

    @Test func validProposalDisplaysVerifiedMappingBeforeSaving() async throws {
        let harness = try ChatTestHarness()
        let record = try #require(await harness.runTool("save_food", args: draft([
            "serving_quantity": .number(2), "serving_unit": .string("slice"),
            "serving_grams": .number(56), "serving_grams_source": .string("Synthetic package label"),
        ])))
        #expect(record.status == .completed)
        let lines = try #require(harness.permissions.requests.last?.detailLines)
        #expect(lines.contains("Nutrition basis: 2 slice"))
        #expect(lines.contains("2 slice = 56 g"))
        #expect(lines.contains("Weight source: Synthetic package label"))
        let food = try #require(try harness.context.fetch(FetchDescriptor<SavedFood>()).first)
        #expect(food.serving?.grams == 56)
        #expect(food.servingQuantity == 2)
    }

    @Test func invalidNewFoodAndEntryFailBeforeApproval() async throws {
        let harness = try ChatTestHarness(healthSyncEnabled: true)
        let args = draft([
            "serving_quantity": .number(100), "serving_unit": .string("g"),
            "serving_grams": .number(50), "meal": .string("Lunch"),
        ])
        for tool in ["save_food", "log_entry"] {
            let record = try #require(await harness.runTool(tool, args: args))
            #expect(record.status == .failed)
            #expect(JSONValue.parse(record.resultJSON)?["field"]?.stringValue == "serving_grams")
        }
        #expect(harness.permissions.requests.isEmpty)
        #expect(try harness.context.fetchCount(FetchDescriptor<SavedFood>()) == 0)
        #expect(harness.nutritionStore.fetchAllEntries().isEmpty)
        #expect(harness.health.syncedEntryIDs.isEmpty)
    }

    @Test func updatePreservesUnrelatedMappingsAndRejectsPartialMutation() async throws {
        let harness = try ChatTestHarness()
        let slice = ServingMapping(from: .init(value: 1, unit: "slice"), to: .init(value: 28, unit: "g"))
        let piece = ServingMapping(from: .init(value: 2, unit: "piece"), to: .init(value: 1, unit: "slice"))
        let food = SavedFood(
            name: "Synthetic food", calories: 100, protein: 5, carbs: 15, fat: 2,
            servingSize: "1 slice (28 g)", serving: .mass(grams: 28),
            servingQuantity: 1, servingUnit: "slice", servingMappings: [slice, piece]
        )
        harness.context.insert(food)
        try harness.context.save()

        let bad = try #require(await harness.runTool("update_food", args: .object([
            "food_id": .string(food.id.uuidString), "name": .string("Should not change"),
            "serving_quantity": .number(2), "serving_description": .string("1 slice (28 g)"),
        ])))
        #expect(bad.status == .failed)
        #expect(harness.permissions.requests.isEmpty)
        #expect(food.name == "Synthetic food")
        #expect(food.servingMappings == [slice, piece])

        let nameOnly = try #require(await harness.runTool("update_food", args: .object([
            "food_id": .string(food.id.uuidString), "name": .string("New name"),
        ])))
        #expect(nameOnly.status == .completed)
        #expect(food.name == "New name")
        #expect(food.servingMappings == [slice, piece])
        #expect(food.servingQuantity == 1)
        #expect(food.serving?.grams == 28)

        let newBasis = try #require(await harness.runTool("update_food", args: .object([
            "food_id": .string(food.id.uuidString), "serving_quantity": .number(2),
            "calories": .number(200),
        ])))
        #expect(newBasis.status == .completed)
        #expect(food.servingMappings == [slice, piece])
        #expect(food.servingQuantity == 2)
        #expect(food.serving?.grams == 56)
        #expect(food.servingSize != "1 slice (28 g)")
        #expect(food.calories == 200)
    }

    @Test func rejectedSavedFoodConversionsNeverLogOrUpdateLastUsed() async throws {
        let harness = try ChatTestHarness()
        let moment = Date(timeIntervalSince1970: 1_000)
        let disconnected = SavedFood(
            name: "Disconnected", createdAt: moment,
            calories: 100, protein: 5, carbs: 15, fat: 2,
            servingQuantity: 1, servingUnit: "bar",
            servingMappings: [.init(from: .init(value: 1, unit: "cup"), to: .init(value: 80, unit: "g"))]
        )
        let contradictory = SavedFood(
            name: "Contradictory", createdAt: moment,
            calories: 100, protein: 5, carbs: 15, fat: 2,
            serving: .mass(grams: 100), servingQuantity: 100, servingUnit: "g",
            servingMappings: [.init(from: .init(value: 1, unit: "oz"), to: .init(value: 100, unit: "g"))]
        )
        harness.context.insert(disconnected)
        harness.context.insert(contradictory)
        for food in [disconnected, contradictory] {
            let record = try #require(await harness.runTool("log_saved_food", args: .object([
                "food_id": .string(food.id.uuidString), "quantity": .number(80),
                "unit": .string("g"), "meal": .string("Lunch"),
            ])))
            #expect(record.status == .failed)
            #expect(food.lastUsedAt == moment)
            #expect(JSONValue.parse(record.resultJSON)?["field"]?.stringValue != nil)
        }
        #expect(harness.permissions.requests.isEmpty)
        #expect(harness.nutritionStore.fetchAllEntries().isEmpty)
    }

    @Test func validAliasedUnitScalesAndLinksSavedFood() async throws {
        let harness = try ChatTestHarness()
        let food = SavedFood(
            name: "Synthetic food", calories: 100, protein: 5, carbs: 15, fat: 2,
            micronutrients: ["iron": .init(value: 8, unit: "mg")],
            serving: .mass(grams: 56), servingQuantity: 2, servingUnit: "slice",
            servingMappings: [.init(from: .init(value: 2, unit: "slice"), to: .init(value: 56, unit: "g"))]
        )
        harness.context.insert(food)
        let record = try #require(await harness.runTool("log_saved_food", args: .object([
            "food_id": .string(food.id.uuidString), "quantity": .number(28),
            "unit": .string("grams"), "meal": .string("Lunch"),
        ])))
        #expect(record.status == .completed)
        let entry = try #require(harness.nutritionStore.fetchAllEntries().first)
        #expect(entry.savedFoodID == food.id)
        #expect(entry.calories == 50)
        #expect(entry.protein == 2.5)
        #expect(entry.micronutrients["iron"]?.value == 4)
    }

    @Test func schemaAndInstructionsExplainServingEquivalence() throws {
        for tool in ["save_food", "log_entry", "update_food"] {
            let spec = try #require(ChatToolRegistry.spec(named: tool))
            let parameters = try #require(spec.parameters)
            let encoded = ChatToolRegistry.geminiSchema(parameters)
            #expect(parameters["properties"]?["serving_grams"]?["type"] == .string("number"))
            #expect(encoded["properties"]?["serving_grams"]?["type"] == .string("NUMBER"))
            #expect(parameters["properties"]?["serving_grams_source"]?["type"] == .string("string"))
        }
        #expect(ChatService.defaultInstructions.contains("Never invent or silently repair a mapping"))
        #expect(AssistantCustomInstructions.appBoundaries.contains("serving_grams_source"))
    }
}
