// Value snapshot of the complete set of fields supported by a saved-food edit.
// AGPL-3.0 License

import Foundation

/// Shared staging and recovery state for saved-food edits. Identity, icons,
/// archive/last-used state and composite/calculator metadata are intentionally
/// outside this edit contract: applying or recovering the snapshot cannot
/// overwrite them.
struct SavedFoodEditState: Equatable {
    var name: String
    var brand: String?
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var micronutrients: [String: MicronutrientValue]
    var servingMetadata: AssistantServingMetadata

    init(food: SavedFood) {
        name = food.name
        brand = food.brand
        calories = food.calories
        protein = food.protein
        carbs = food.carbs
        fat = food.fat
        micronutrients = food.micronutrients
        servingMetadata = AssistantServingMetadata(food: food)
    }

    private func apply(to food: SavedFood) {
        food.name = name
        food.brand = brand
        food.calories = calories
        food.protein = protein
        food.carbs = carbs
        food.fat = fat
        food.micronutrients = micronutrients
        food.servingSize = servingMetadata.description
        food.servingQuantity = servingMetadata.quantity
        food.servingUnit = servingMetadata.unit
        food.serving = servingMetadata.serving
        food.servingMappings = servingMetadata.mappings
    }

    /// Install the staged value only at the save boundary and restore the
    /// previous complete editable state if persistence fails. Both operations
    /// use one field mapping; no context-wide rollback of unrelated edits.
    func commit(to food: SavedFood, save: () -> Bool) -> Bool {
        let before = Self(food: food)
        apply(to: food)
        guard save() else {
            before.apply(to: food)
            return false
        }
        return true
    }
}
