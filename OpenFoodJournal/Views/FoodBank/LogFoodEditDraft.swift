// OpenFoodJournal — Buffered Saved Food edits shared by the inline Log Food UI.
// AGPL-3.0 License

import Foundation
import Observation

/// Values touched by the editor only. The user's shelf state, generated art,
/// linkage, nutrition basis, and last-used information are not editable here.
struct LogFoodEditedValues: Equatable {
    var name: String
    var brand: String?
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var micronutrients: [String: MicronutrientValue]
    var servingSize: String?
    var mappings: [ServingMapping]

    init(food: SavedFood) {
        name = food.name
        brand = food.brand
        calories = food.calories
        protein = food.protein
        carbs = food.carbs
        fat = food.fat
        micronutrients = food.micronutrients
        servingSize = food.servingSize
        mappings = food.servingMappings
    }

    // Mappings are applied separately through NutritionStore, which also
    // propagates them to linked journal entries and persists once.
    func applyFields(to food: SavedFood) {
        food.name = name
        food.brand = brand
        food.calories = calories
        food.protein = protein
        food.carbs = carbs
        food.fat = fat
        food.micronutrients = micronutrients
        food.servingSize = servingSize
    }
}

struct LogFoodMappingDraft: Identifiable {
    let id = UUID()
    private let original: ServingMapping
    private let isNew: Bool
    private let initialAmountText: String
    var toAmount: String
    var toUnit: String
    var toDescription: String

    init(_ mapping: ServingMapping, isNew: Bool = false) {
        original = mapping
        self.isNew = isNew
        initialAmountText = LogFoodEditDraft.formatted(mapping.to.value)
        toAmount = initialAmountText
        toUnit = mapping.to.unit
        toDescription = mapping.to.unitDescription ?? ""
    }

    var from: ServingAmount { original.from }
    var initialMapping: ServingMapping { original }

    var mapping: ServingMapping? {
        // Unedited legacy rows are not silently normalized or invalidated
        // by an unrelated food edit; edited and newly added rows must parse.
        if !isNew, !hasChanges { return original }
        let unit = toUnit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let amount = LogFoodEditDraft.number(toAmount, originally: original.to.value), amount > 0,
              original.from.value.isFinite, original.from.value > 0,
              !original.from.unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !unit.isEmpty else { return nil }
        var result = original
        result.to.value = amount
        result.to.unit = unit
        let description = toDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        result.to.unitDescription = description.isEmpty ? nil : description
        return result
    }

    var hasChanges: Bool {
        toAmount != initialAmountText ||
            toUnit != original.to.unit || toDescription != (original.to.unitDescription ?? "")
    }
}

/// A session-local draft. The view never writes SwiftData while editing,
/// adding/removing units or nutrients, or dismissing the discard dialog.
@MainActor
@Observable
final class LogFoodEditDraft {
    private let original: LogFoodEditedValues
    private let serving: ServingSize?
    let baseUnit: String

    var name: String
    var brand: String
    var calories: String
    var protein: String
    var carbs: String
    var fat: String
    var servingSize: String
    var micronutrientValues: [String: String]
    var micronutrientUnits: [String: String]
    var mappings: [LogFoodMappingDraft]

    init(food: SavedFood) {
        original = LogFoodEditedValues(food: food)
        serving = food.serving
        baseUnit = food.servingUnit ?? "serving"
        name = food.name
        brand = food.brand ?? ""
        calories = Self.formatted(food.calories)
        protein = Self.formatted(food.protein)
        carbs = Self.formatted(food.carbs)
        fat = Self.formatted(food.fat)
        servingSize = food.servingSize ?? ""
        micronutrientValues = food.micronutrients.mapValues { Self.formatted($0.value) }
        micronutrientUnits = food.micronutrients.mapValues(\.unit)
        mappings = food.servingMappings.map { LogFoodMappingDraft($0) }
    }

    /// No grouping separators (the numeric parser accepts decimal . or ,).
    /// Preserve the exact stored Double if its display text was not changed,
    /// including values more precise than this readable editing format.
    static func formatted(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
    }

    static func number(_ text: String, originally original: Double? = nil) -> Double? {
        if let original, text == formatted(original), original.isFinite, original >= 0 { return original }
        guard let value = OFJNumericInput.parse(text), value >= 0 else { return nil }
        return value
    }

    var sortedMicronutrientKeys: [String] {
        LogFoodPresentation.orderedMicronutrientKeys(Array(micronutrientValues.keys))
    }

    var availableMicronutrients: [KnownMicronutrient] {
        let recorded = Set(micronutrientValues.keys.map { KnownMicronutrients.find($0)?.id ?? $0 })
        return KnownMicronutrients.all.filter { !recorded.contains($0.id) }
    }

    func addMicronutrient(_ nutrient: KnownMicronutrient) {
        guard availableMicronutrients.contains(where: { $0.id == nutrient.id }) else { return }
        micronutrientValues[nutrient.id] = "0"
        micronutrientUnits[nutrient.id] = nutrient.unit
    }

    func removeMicronutrient(_ key: String) {
        micronutrientValues.removeValue(forKey: key)
        micronutrientUnits.removeValue(forKey: key)
    }

    var mappingUnits: [String] {
        let custom = mappings.flatMap { [$0.from.unit, $0.toUnit] }
        let units = Set((serving?.availableUnits ?? []) + [baseUnit] + custom)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return LogFoodPresentation.orderedUnits(Array(units), baseUnit: baseUnit)
    }

    var mappingSource: String { mappingUnits.contains("cup") ? "cup" : baseUnit }

    func addMapping(_ mapping: ServingMapping) {
        mappings.append(LogFoodMappingDraft(mapping, isNew: true))
    }

    func removeMapping(_ id: UUID) {
        mappings.removeAll { $0.id == id }
    }

    var hasChanges: Bool {
        name != original.name || brand != (original.brand ?? "") ||
            calories != Self.formatted(original.calories) || protein != Self.formatted(original.protein) ||
            carbs != Self.formatted(original.carbs) || fat != Self.formatted(original.fat) ||
            servingSize != (original.servingSize ?? "") ||
            micronutrientValues != original.micronutrients.mapValues { Self.formatted($0.value) } ||
            micronutrientUnits != original.micronutrients.mapValues(\.unit) ||
            mappings.count != original.mappings.count ||
            zip(mappings, original.mappings).contains { draft, existing in
                draft.hasChanges || draft.initialMapping != existing
            }
    }

    var canSave: Bool { editedValues != nil }

    var editedValues: LogFoodEditedValues? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              let calories = Self.number(calories, originally: original.calories),
              let protein = Self.number(protein, originally: original.protein),
              let carbs = Self.number(carbs, originally: original.carbs),
              let fat = Self.number(fat, originally: original.fat) else { return nil }
        var micronutrients: [String: MicronutrientValue] = [:]
        for (key, text) in micronutrientValues {
            guard let value = Self.number(text, originally: original.micronutrients[key]?.value),
                  let unit = micronutrientUnits[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !unit.isEmpty else { return nil }
            micronutrients[key] = MicronutrientValue(value: value, unit: unit)
        }
        let validMappings = mappings.compactMap(\.mapping)
        guard validMappings.count == mappings.count else { return nil }
        var result = original
        result.name = name
        let brand = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        result.brand = brand.isEmpty ? nil : brand
        result.calories = calories
        result.protein = protein
        result.carbs = carbs
        result.fat = fat
        result.micronutrients = micronutrients
        let servingSize = servingSize.trimmingCharacters(in: .whitespacesAndNewlines)
        result.servingSize = servingSize.isEmpty ? nil : servingSize
        result.mappings = validMappings
        return result
    }

    @discardableResult
    func save(to food: SavedFood, store: NutritionStore) -> Bool {
        guard let values = editedValues else { return false }
        return store.saveEditedFood(food, values: values)
    }
}
