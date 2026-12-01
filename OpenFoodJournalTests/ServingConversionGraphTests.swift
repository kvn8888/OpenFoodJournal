// OpenFoodJournal — Shared serving conversion behavior
import Foundation
import Testing
@testable import OpenFoodJournal

@MainActor
struct ServingConversionGraphTests {
    private func map(_ from: Double, _ fromUnit: String, _ to: Double, _ toUnit: String) -> ServingMapping {
        .init(from: .init(value: from, unit: fromUnit), to: .init(value: to, unit: toUnit))
    }

    private func converter(
        quantity: Double = 1, unit: String, serving: ServingSize? = nil, mappings: [ServingMapping] = []
    ) -> ServingConverter {
        ServingConverter(calories: 100, protein: 10, carbs: 15, fat: 2, quantity: quantity,
                         unit: unit, serving: serving, mappings: mappings)
    }

    @Test func aliasesAreSharedWithoutExpandingSpokenPrefixParsing() throws {
        let aliases = [
            (" grams ", "g"), ("Ounces", "oz"), ("millilitres", "mL"),
            ("FL  OZ", "fl oz"), ("pies", "pie"), ("Scoops", "scoop"),
            ("Bars", "bar"), ("EGGS", "egg"), ("Cookies", "cookie"),
        ]
        for (input, canonical) in aliases {
            #expect(ServingUnitCatalog.canonical(input) == canonical)
            #expect(SiriFoodUnits.normalized(input) == canonical)
            #expect(converter(unit: canonical).conversionFactor(for: input) == 1)
        }
        #expect(ServingUnitCatalog.canonical(" Box Size ") == "Box Size")
        #expect(SiriFoodUnits.matches("Boxes", "box"))
        #expect(SiriFoodUnits.spokenPrefix(in: "egg salad")?.unit == nil)
        #expect(!SiriFoodUnits.isKnown("bars"))
        #expect(SiriFoodUnits.spokenPrefix(in: "scoops of yogurt")?.unit == "scoop")
        #expect(SiriFoodUnits.spokenPrefix(in: "fluid ounces of milk")?.unit == "fl oz")
        let metadata = try AssistantServingValidation.proposal(.object([
            "serving_quantity": .number(1), "serving_unit": .string("Scoops"),
        ]))
        #expect(metadata.unit == "scoop")
    }

    @Test func standardMassVolumeAndDensityUseTheSameNumericalFacts() throws {
        let weight = ServingConversionGraph(quantity: 100, unit: "grams", serving: .mass(grams: 100), mappings: [])
        let strictWeight = try weight.validatedResolution()
        #expect(strictWeight.conversionFactor(for: "kg") == weight.conversionFactor(for: "kg"))
        #expect(strictWeight.conversionFactor(for: "kg") == 0.001)
        #expect(weight.conversionFactor(for: "mL") == nil)

        let volume = ServingConversionGraph(quantity: 100, unit: "ml", serving: .volume(ml: 100), mappings: [])
        let strictVolume = try volume.validatedResolution()
        #expect(strictVolume.conversionFactor(for: "liters") == 0.001)
        #expect(volume.conversionFactor(for: "g") == nil)

        let both = ServingConversionGraph(quantity: 1, unit: "cup",
                                          serving: .both(grams: 180, ml: 236.588), mappings: [])
        let strictBoth = try both.validatedResolution()
        let grams = try #require(strictBoth.conversionFactor(for: "grams"))
        #expect(abs(grams - 180) < 0.000_001)
        #expect(grams == both.conversionFactor(for: "g"))
        #expect(strictBoth.conversionFactor(for: "mL") == ServingSize.volumeConversions["cup"])
    }

    @Test func existingDirectMappingPrecedenceIsSharedWithinRoundingTolerance() throws {
        let metadata = AssistantServingMetadata(quantity: 1, unit: "bar", serving: .mass(grams: 99),
                                                mappings: [map(1, "bar", 100, "g")])
        let graph = ServingConversionGraph(quantity: 1, unit: "bar", serving: metadata.serving, mappings: metadata.mappings)
        let strict = try graph.validatedResolution()
        let display = converter(unit: "bar", serving: metadata.serving, mappings: metadata.mappings)
        #expect(strict.conversionFactor(for: "g") == 100)
        #expect(display.conversionFactor(for: "g") == 100)
        #expect(try AssistantServingValidation.factors(for: metadata)["g"] == 100)

        // A chained explicit mapping also takes precedence over a weaker
        // rounded structured mass bridge, as in the pre-refactor converter.
        let chained = converter(unit: "scoop", serving: .mass(grams: 28),
                                mappings: [map(1, "scoop", 1, "ounce")])
        let grams = try #require(chained.conversionFactor(for: "g"))
        #expect(abs(grams - 28.3495) < 0.000_001)
    }

    @Test func transitivelyMappedUnitsReachTheSameAmountInAssistantAndPicker() throws {
        let mappings = [
            map(1, "scoop", 2, "pieces"), map(2, "piece", 1, "bar"), map(1, "bars", 40, "grams"),
        ]
        let food = SavedFood(name: "Fixture", calories: 100, protein: 10, carbs: 15, fat: 2,
                             servingQuantity: 1, servingUnit: "Scoop", servingMappings: mappings)
        let display = converter(unit: "Scoop", mappings: mappings)
        // Keep raw visible stored labels. Shared lookup normalizes aliases.
        #expect(display.availableUnits.contains("grams"))
        #expect(display.conversionFactor(for: "g") == 40)
        #expect(display.conversionFactor(for: "piece") == 2)
        #expect(display.conversionFactor(for: "mL") == nil)
        let amount = try AssistantServingValidation.logAmount(.object([
            "quantity": .number(20), "unit": .string("grams"),
        ]), food: food)
        #expect(amount.nutritionFactor == 0.5)
        #expect(display.scaledCalories(quantity: 20, unit: "grams") == 50)
    }

    @Test func legacyDisplayPreservesExistingPrecedenceButStrictWritesRejectConflicts() throws {
        let mappings = [map(1, "serving", 100, "g")]
        // Existing journal snapshot shape: structured total and direct mapping
        // disagree. The displayed legacy direct conversion is unchanged.
        let display = converter(quantity: 2, unit: "serving", serving: .mass(grams: 100), mappings: mappings)
        #expect(display.conversionFactor(for: "g") == 100)
        #expect(display.scaledCalories(quantity: 200, unit: "g") == 100)
        let graph = ServingConversionGraph(quantity: 2, unit: "serving", serving: .mass(grams: 100), mappings: mappings)
        do {
            _ = try graph.validatedResolution()
            Issue.record("Contradictory legacy metadata must fail strict validation")
        } catch let error as ServingConversionGraph.ValidationError {
            #expect(error.field == "serving_grams")
        }
    }

    @Test func disconnectedAndMalformedPathsAreRejectedWithoutInventingAConversion() throws {
        let detached = [map(1, "oz", 28.3495, "g")]
        let display = converter(unit: "bar", mappings: detached)
        #expect(display.conversionFactor(for: "g") == nil)
        #expect(display.factorFor("g") == 1) // established legacy display fallback
        do {
            let graph = ServingConversionGraph(quantity: 1, unit: "bar", serving: nil, mappings: detached)
            _ = try graph.validatedResolution()
            Issue.record("Detached mapping unexpectedly passed")
        } catch let error as ServingConversionGraph.ValidationError {
            #expect(error.field == "serving_mappings[0]")
        }

        let invalid = [map(0, "bar", 40, "g")]
        #expect(converter(unit: "bar", mappings: invalid).conversionFactor(for: "g") == nil)
        do {
            let graph = ServingConversionGraph(quantity: 1, unit: "bar", serving: nil, mappings: invalid)
            _ = try graph.validatedResolution()
            Issue.record("Invalid mapping unexpectedly passed")
        } catch let error as ServingConversionGraph.ValidationError {
            #expect(error.field == "serving_mappings[0].from")
        }
    }

    @Test func mappingServingAliasDoesNotInventARequestedWholeServingUnit() throws {
        let mappings = [map(1, "serving", 28, "g")]
        let graph = ServingConversionGraph(quantity: 2, unit: "slices", serving: nil, mappings: mappings)
        let strict = try graph.validatedResolution()
        #expect(strict.conversionFactor(for: "g") == 28)
        #expect(strict.conversionFactor(for: "serving") == nil)
        // The Siri service's existing full-baseline fallback remains distinct.
        // No structured or mapped fact authorizes a different dimension.
        #expect(strict.conversionFactor(for: "kg") != nil) // existing mapped standard path
        #expect(strict.conversionFactor(for: "mL") == nil)
    }
}
