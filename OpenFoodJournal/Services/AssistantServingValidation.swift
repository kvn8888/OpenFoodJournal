// Provider-neutral Assistant serving validation. Unlike the legacy display
// converter, proposed Assistant writes may not substitute 1:1 for an unknown
// conversion or silently repair contradictory arguments.
import Foundation

nonisolated struct AssistantServingError: LocalizedError, Sendable {
    let field: String
    let reason: String

    var errorDescription: String? { "\(field): \(reason)" }
}

struct AssistantServingMetadata {
    var description: String?
    var quantity: Double?
    var unit: String?
    var serving: ServingSize?
    var mappings: [ServingMapping]

    init(
        description: String? = nil,
        quantity: Double? = nil,
        unit: String? = nil,
        serving: ServingSize? = nil,
        mappings: [ServingMapping] = []
    ) {
        self.description = description
        self.quantity = quantity
        self.unit = unit
        self.serving = serving
        self.mappings = mappings
    }

    init(food: SavedFood) {
        self.init(description: food.servingSize, quantity: food.servingQuantity,
                  unit: food.servingUnit, serving: food.serving, mappings: food.servingMappings)
    }

    var reviewLines: [String] {
        var lines: [String] = []
        if let quantity, let unit {
            lines.append("Nutrition basis: \(quantity.formatted()) \(unit)")
        }
        if let grams = serving?.grams {
            lines.append("Weight of this amount: \(grams.formatted()) g")
        }
        if let ml = serving?.ml {
            lines.append("Volume of this amount: \(ml.formatted()) mL")
        }
        lines += mappings.map { "\($0.from.displayString) = \($0.to.displayString)" }
        return lines
    }
}

enum AssistantServingValidation {
    static func close(_ lhs: Double, _ rhs: Double) -> Bool {
        ServingConversionGraph.equivalent(lhs, rhs)
    }

    static func positive(_ value: Double, field: String) throws -> Double {
        guard value.isFinite, value > 0 else {
            throw AssistantServingError(field: field, reason: "must be a positive finite number")
        }
        return value
    }

    static func suppliedNumber(_ args: JSONValue, key: String) throws -> Double? {
        guard let field = args[key] else { return nil }
        guard let value = field.doubleValue else {
            throw AssistantServingError(field: key, reason: "must be a positive finite number; omit if unknown")
        }
        return try positive(value, field: key)
    }

    private static func suppliedUnit(_ args: JSONValue, key: String) throws -> String? {
        guard let field = args[key] else { return nil }
        guard let value = field.stringValue else {
            throw AssistantServingError(field: key, reason: "must be a nonempty unit string")
        }
        let unit = ServingUnitCatalog.canonical(value)
        guard !unit.isEmpty else {
            throw AssistantServingError(field: key, reason: "must be a nonempty unit string")
        }
        return unit
    }

    // Only parse a complete, unambiguous amount/equivalence. Never extract a
    // random number from a description such as "3 pieces from a 200 g bag".
    private static func parsedLabel(_ text: String?) -> (quantity: Double, unit: String, grams: Double?)? {
        guard let text else { return nil }
        let amount = #"([+-]?(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+))"#
        let unit = #"([A-Za-z]+(?:\s+[A-Za-z]+)*?)"#
        let mass = #"(?:g|grams?)"#
        func groups(_ pattern: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
            else { return nil }
            return (1..<match.numberOfRanges).compactMap { index in
                Range(match.range(at: index), in: text).map { String(text[$0]) }
            }
        }
        for delimiter in [#"\s*=\s*"#, #"\s*\(\s*"#] {
            let closing = delimiter.contains("(") ? #"\s*\)"# : ""
            if let parts = groups("^\\s*" + amount + "\\s*" + unit + delimiter + amount + "\\s*" + mass + closing + "\\s*$"),
               parts.count == 3, let quantity = Double(parts[0]), let grams = Double(parts[2]) {
                return (quantity, ServingUnitCatalog.canonical(parts[1]), grams)
            }
        }
        // A plain count or known standard measure is sufficient for the
        // nutrition basis but not for a custom weight equivalence.
        if let parts = groups("^\\s*" + amount + "\\s*" + unit + "\\s*$"),
           parts.count == 2, let quantity = Double(parts[0]) {
            return (quantity, ServingUnitCatalog.canonical(parts[1]), nil)
        }
        return nil
    }

    static func proposal(_ args: JSONValue, fallback: AssistantServingMetadata? = nil) throws -> AssistantServingMetadata {
        var description = args["serving_description"]?.stringValue ?? fallback?.description
        let parsed = parsedLabel(args["serving_description"]?.stringValue)
        let explicitQuantity = try suppliedNumber(args, key: "serving_quantity")
        let explicitUnit = try suppliedUnit(args, key: "serving_unit")
        let explicitGrams = args["serving_grams"] == .null ? nil : try suppliedNumber(args, key: "serving_grams")
        let legacyGrams = args["serving_weight_grams"] == .null ? nil : try suppliedNumber(args, key: "serving_weight_grams")
        if let explicitGrams, let legacyGrams, !close(explicitGrams, legacyGrams) {
            throw AssistantServingError(field: "serving_grams", reason: "conflicts with serving_weight_grams")
        }
        if let parsed {
            _ = try positive(parsed.quantity, field: "serving_description")
            if let grams = parsed.grams { _ = try positive(grams, field: "serving_description") }
        }
        // Unrelated updates preserve the existing optional values and every
        // mapping verbatim (including legacy records that lack a baseline).
        if var fallback, explicitQuantity == nil, explicitUnit == nil,
           explicitGrams == nil, legacyGrams == nil, parsed == nil {
            fallback.description = description
            return fallback
        }

        let quantity = try positive(explicitQuantity ?? parsed?.quantity ?? fallback?.quantity ?? 1,
                                    field: "serving_quantity")
        let unit = ServingUnitCatalog.canonical(explicitUnit ?? parsed?.unit ?? fallback?.unit ?? "serving")
        guard !unit.isEmpty else { throw AssistantServingError(field: "serving_unit", reason: "must not be empty") }

        var grams = explicitGrams ?? legacyGrams ?? parsed?.grams
        if let grams, let labelGrams = parsed?.grams, !close(grams, labelGrams) {
            throw AssistantServingError(field: "serving_grams", reason: "conflicts with serving_description")
        }
        // For a mass baseline the complete weight is fixed by the standard
        // table, not a food-specific guess. Likewise for a volume baseline.
        if let conversion = ServingSize.massConversions[unit] {
            let expected = try positive(quantity * conversion, field: "serving_quantity")
            if let grams, !close(grams, expected) {
                throw AssistantServingError(field: "serving_grams", reason: "must equal the complete \(quantity.formatted()) \(unit) amount (\(expected.formatted()) g)")
            }
            grams = expected
        }
        var ml = try ServingSize.volumeConversions[unit].map {
            try positive(quantity * $0, field: "serving_quantity")
        }

        var mappings = fallback?.mappings ?? []
        var establishedGrams: Double?
        if let fallback {
            let previousUnit = ServingUnitCatalog.canonical(fallback.unit ?? "serving")
            let previousQuantity = fallback.quantity ?? 1
            let changedBasis = unit != previousUnit || quantity != previousQuantity

            if changedBasis || grams == nil || ml == nil || explicitGrams != nil || legacyGrams != nil || parsed?.grams != nil {
                // Derive a new total from a known old per-unit conversion,
                // never re-use an absolute gram weight for a different basis.
                let oldFactors = try factors(for: fallback)
                if let perNewUnit = oldFactors[unit] {
                    if let oldGrams = oldFactors["g"] {
                        establishedGrams = quantity * oldGrams / perNewUnit
                        if grams == nil { grams = establishedGrams }
                    }
                    if ml == nil, let oldML = oldFactors["mL"] {
                        ml = quantity * oldML / perNewUnit
                    }
                } else if changedBasis && (fallback.serving != nil || !mappings.isEmpty) {
                    throw AssistantServingError(field: "serving_unit", reason: "new basis has no established conversion from the existing serving; supply a consistent known serving instead")
                }
            }
            if unit != previousUnit {
                // "serving" is a legacy alias for the base unit. Changing a
                // literal serving basis while old mappings use that alias
                // would change their meaning; require an explicit manual edit.
                if previousUnit == "serving", mappings.contains(where: {
                    ServingUnitCatalog.canonical($0.from.unit) == "serving" || ServingUnitCatalog.canonical($0.to.unit) == "serving"
                }) {
                    throw AssistantServingError(field: "serving_unit", reason: "changing the base would reinterpret existing serving aliases; review the saved food's conversions first")
                }
                mappings = mappings.map { mapping in
                    var result = mapping
                    if ServingUnitCatalog.canonical(result.from.unit) == "serving" { result.from.unit = previousUnit }
                    if ServingUnitCatalog.canonical(result.to.unit) == "serving" { result.to.unit = previousUnit }
                    return result
                }
            }
            // The old label is not an authority for a changed nutrition amount.
            let changedGrams = grams.flatMap { proposed in establishedGrams.map { !close($0, proposed) } } == true
            if (changedBasis || changedGrams),
               args["serving_description"] == nil {
                description = nil
            }
        }
        if let grams { _ = try positive(grams, field: "serving_grams") }
        if let ml { _ = try positive(ml, field: "serving_quantity") }

        // Verify explicit fields against a complete measurement in the
        // label, including different standard units (1 oz vs 28 g).
        if let parsed {
            if parsed.unit == unit && !close(parsed.quantity, quantity) {
                throw AssistantServingError(field: "serving_quantity", reason: "conflicts with serving_description")
            }
            if parsed.unit != unit {
                let labelMass = parsed.grams ?? ServingSize.massConversions[parsed.unit].map { parsed.quantity * $0 }
                let labelVolume = ServingSize.volumeConversions[parsed.unit].map { parsed.quantity * $0 }
                let matches = (labelMass.flatMap { mass in grams.map { close(mass, $0) } } == true)
                    || (labelVolume.flatMap { volume in ml.map { close(volume, $0) } } == true)
                guard matches else {
                    throw AssistantServingError(field: "serving_unit", reason: "conflicts with serving_description; use the same nutrition basis")
                }
            }
        }

        if let grams, ServingSize.massConversions[unit] == nil,
           (explicitGrams != nil || legacyGrams != nil), parsed?.grams == nil,
           establishedGrams.map({ close($0, grams) }) != true {
            // Source is model-supplied context, not independently verified by
            // the app. Require it for new food-specific structured weights,
            // while preserving the historical complete-label shape.
            guard let source = args["serving_grams_source"]?.stringValue,
                  !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AssistantServingError(field: "serving_grams_source", reason: "identify the label, reliable source or user measurement for this food-specific weight; omit the weight if unknown")
            }
        }
        let serving: ServingSize?
        switch (grams, ml) {
        case let (grams?, ml?): serving = .both(grams: grams, ml: ml)
        case let (grams?, nil): serving = .mass(grams: grams)
        case let (nil, ml?): serving = .volume(ml: ml)
        case (nil, nil): serving = nil
        }
        if let grams, ServingSize.massConversions[unit] == nil {
            // A direct food-specific equivalence is supported by explicitly
            // supplied grams, a complete label, or the established old graph.
            func isDirectGramMapping(_ mapping: ServingMapping) -> Bool {
                let from = ServingUnitCatalog.mappingUnit(mapping.from.unit, base: unit)
                let to = ServingUnitCatalog.mappingUnit(mapping.to.unit, base: unit)
                return (from == unit && to == "g") || (from == "g" && to == unit)
            }
            if (explicitGrams != nil || legacyGrams != nil || parsed?.grams != nil),
               establishedGrams.map({ !close($0, grams) }) == true {
                // An explicitly supplied correction replaces only the direct
                // gram equivalence for this basis. Other mappings remain and
                // must agree with the proposed graph.
                mappings.removeAll(where: isDirectGramMapping)
            }
            if !mappings.contains(where: isDirectGramMapping) {
                mappings.append(.init(from: .init(value: quantity, unit: unit),
                                      to: .init(value: grams, unit: "g")))
            }
        }
        if description == nil, fallback?.description != nil {
            description = "\(quantity.formatted()) \(unit)"
        }
        let metadata = AssistantServingMetadata(description: description, quantity: quantity, unit: unit,
                                                serving: serving, mappings: mappings)
        _ = try factors(for: metadata)
        return metadata
    }

    private static func conversionGraph(for metadata: AssistantServingMetadata) -> ServingConversionGraph {
        ServingConversionGraph(
            quantity: metadata.quantity ?? 1, unit: metadata.unit ?? "serving",
            serving: metadata.serving, mappings: metadata.mappings
        )
    }

    private static func validatedResolution(_ graph: ServingConversionGraph) throws -> ServingConversionGraph.Resolution {
        do { return try graph.validatedResolution() }
        catch let error as ServingConversionGraph.ValidationError {
            throw AssistantServingError(field: error.field, reason: error.reason)
        }
    }

    /// The shared graph resolves and validates the serving metadata.
    static func factors(for metadata: AssistantServingMetadata) throws -> [String: Double] {
        try validatedResolution(conversionGraph(for: metadata)).factors
    }

    struct LogAmount {
        let quantity: Double
        let unit: String
        let nutritionFactor: Double
    }

    static func logAmount(_ args: JSONValue, food: SavedFood) throws -> LogAmount {
        let metadata = AssistantServingMetadata(food: food)
        let baseQuantity = try positive(metadata.quantity ?? 1, field: "serving_quantity")
        let quantity = try suppliedNumber(args, key: "quantity") ?? baseQuantity
        let unit = try suppliedUnit(args, key: "unit") ?? ServingUnitCatalog.canonical(metadata.unit ?? "serving")
        let graph = conversionGraph(for: metadata)
        let resolution = try validatedResolution(graph)
        // Match the same selectable paths the display converter uses.
        let available = Set(graph.availableUnits.map { ServingUnitCatalog.canonical($0) })
        guard available.contains(unit), let conversion = resolution.conversionFactor(for: unit) else {
            let supported = available.sorted().filter { resolution.conversionFactor(for: $0) != nil }.joined(separator: ", ")
            throw AssistantServingError(field: "unit", reason: "no valid supported conversion to \(unit); valid units: \(supported). Correct the saved food's mapping if needed")
        }
        let nutritionFactor = try positive((quantity / conversion) / baseQuantity, field: "quantity")
        let values = [food.calories, food.protein, food.carbs, food.fat] + food.micronutrients.values.map(\.value)
        guard values.allSatisfy({ ($0 * nutritionFactor).isFinite }) else {
            throw AssistantServingError(field: "quantity", reason: "scaled nutrition is not finite")
        }
        return LogAmount(quantity: quantity, unit: unit, nutritionFactor: nutritionFactor)
    }
}
