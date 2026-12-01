// OpenFoodJournal — ServingConverter
// Centralises serving-unit conversion logic used by EditEntryView and LogFoodSheet.
// Given a food's baseline macros, serving info, and mappings, this struct can:
//   1. List all available units the user can pick from
//   2. Convert between any two units (factorFor)
//   3. Scale macros for a given quantity + unit combo
// AGPL-3.0 License

import Foundation

/// Pure-value helper that encapsulates all serving-unit math.
/// Both EditEntryView (NutritionEntry) and LogFoodSheet (SavedFood) create one
/// and delegate conversion/scaling to it, eliminating ~80 lines of duplicated logic.
struct ServingConverter {
    // ── Baseline snapshot (set once at init, never mutated) ────────

    /// The food's stored macros at baseline quantity/unit
    let baseCalories: Double
    let baseProtein: Double
    let baseCarbs: Double
    let baseFat: Double

    /// The food's stored serving quantity (e.g. 1.0) — invalid amounts fall back to 0.01 to avoid /0
    let baseQuantity: Double

    /// The food's stored serving unit (e.g. "cup", "serving")
    let baseUnit: String

    /// Structured serving info (optional — provides standard conversion tables)
    let serving: ServingSize?

    /// Custom per-food unit mappings (e.g. "1 cup = 244 g")
    let mappings: [ServingMapping]
    private let graph: ServingConversionGraph

    // MARK: - Init

    /// Creates a converter from raw values.
    /// `baseQuantity` preserves valid positive amounts; invalid values fall back to 0.01.
    init(
        calories: Double,
        protein: Double,
        carbs: Double,
        fat: Double,
        quantity: Double,
        unit: String,
        serving: ServingSize?,
        mappings: [ServingMapping]
    ) {
        self.baseCalories = calories
        self.baseProtein = protein
        self.baseCarbs = carbs
        self.baseFat = fat
        self.baseQuantity = quantity.isFinite && quantity > 0 ? quantity : 0.01
        self.baseUnit = unit
        self.serving = serving
        self.mappings = mappings
        self.graph = ServingConversionGraph(
            quantity: self.baseQuantity, unit: unit, serving: serving, mappings: mappings
        )
    }

    // MARK: - Available units

    /// Keep the existing raw picker labels. The graph normalizes aliases for
    /// conversion without rewriting stored user-defined unit labels.
    var availableUnits: [String] { graph.availableUnits }

    // MARK: - Unit conversion

    /// How many of `unit` equal one base unit. The existing display fallback
    /// remains 1:1 for legacy/incomplete records; mutation paths requiring a
    /// known conversion must use the optional factor instead.
    func factorFor(_ unit: String) -> Double {
        conversionFactor(for: unit) ?? 1.0
    }

    func conversionFactor(for unit: String) -> Double? {
        graph.conversionFactor(for: unit)
    }

    // MARK: - Scaled macros

    /// Returns scaled macros for a given quantity and unit.
    /// Formula: (macros per base-unit) / factorFor(unit) * quantity
    func scaledCalories(quantity: Double, unit: String) -> Double {
        (baseCalories / baseQuantity) / factorFor(unit) * quantity
    }

    func scaledProtein(quantity: Double, unit: String) -> Double {
        (baseProtein / baseQuantity) / factorFor(unit) * quantity
    }

    func scaledCarbs(quantity: Double, unit: String) -> Double {
        (baseCarbs / baseQuantity) / factorFor(unit) * quantity
    }

    func scaledFat(quantity: Double, unit: String) -> Double {
        (baseFat / baseQuantity) / factorFor(unit) * quantity
    }

    /// Scales a micronutrient snapshot with the same serving factor as macros.
    func scaledMicronutrients(
        _ micronutrients: [String: MicronutrientValue],
        quantity: Double,
        unit: String
    ) -> [String: MicronutrientValue] {
        let factor = (quantity / factorFor(unit)) / baseQuantity
        return micronutrients.mapValues {
            MicronutrientValue(value: $0.value * factor, unit: $0.unit)
        }
    }

}
