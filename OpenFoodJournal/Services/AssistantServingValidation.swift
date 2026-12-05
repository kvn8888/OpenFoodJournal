// Provider-neutral Assistant serving validation. Unlike the legacy display
// converter, proposed Assistant writes may not substitute 1:1 for an unknown
// conversion or silently repair contradictory arguments.
import Foundation

nonisolated struct AssistantServingError: LocalizedError, Sendable {
    let field: String
    let reason: String

    var errorDescription: String? { "\(field): \(reason)" }
}

struct AssistantServingMetadata: Equatable {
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
    // A comparison permits normal label rounding (e.g. 1 oz = 28 g).
    // Neither a dimension mismatch nor an absent conversion is rounding.
    private static let relativeTolerance = 0.02

    static func close(_ lhs: Double, _ rhs: Double) -> Bool {
        lhs.isFinite && rhs.isFinite &&
            abs(lhs - rhs) <= max(abs(lhs), abs(rhs)) * relativeTolerance
    }

    static func canonicalUnit(_ unit: String) -> String {
        let trimmed = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed.lowercased() {
        case "g", "gram", "grams": return "g"
        case "kg", "kilogram", "kilograms": return "kg"
        case "oz", "ounce", "ounces": return "oz"
        case "lb", "lbs", "pound", "pounds": return "lb"
        case "ml", "milliliter", "milliliters", "millilitre", "millilitres": return "mL"
        case "l", "liter", "liters", "litre", "litres": return "L"
        case "cup", "cups": return "cup"
        case "tbsp", "tablespoon", "tablespoons": return "tbsp"
        case "tsp", "teaspoon", "teaspoons": return "tsp"
        case "fl oz", "fluid ounce", "fluid ounces": return "fl oz"
        case "serving", "servings": return "serving"
        case "bar", "bars": return "bar"
        case "piece", "pieces": return "piece"
        case "slice", "slices": return "slice"
        case "egg", "eggs": return "egg"
        case "cookie", "cookies": return "cookie"
        case "bottle", "bottles": return "bottle"
        case "can", "cans": return "can"
        case "bowl", "bowls": return "bowl"
        default: return trimmed
        }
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
        let unit = canonicalUnit(value)
        guard !unit.isEmpty else {
            throw AssistantServingError(field: key, reason: "must be a nonempty unit string")
        }
        return unit
    }

    private struct ServingLabel {
        let quantity: Double
        let unit: String
        let grams: Double?
    }

    // Only parse a complete, unambiguous amount/equivalence. Never extract a
    // random number from a description such as "3 pieces from a 200 g bag".
    private static func parsedLabel(_ text: String?) -> ServingLabel? {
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
                return ServingLabel(quantity: quantity, unit: canonicalUnit(parts[1]), grams: grams)
            }
        }
        // A plain count or known standard measure is sufficient for the
        // nutrition basis but not for a custom weight equivalence.
        if let parts = groups("^\\s*" + amount + "\\s*" + unit + "\\s*$"),
           parts.count == 2, let quantity = Double(parts[0]) {
            return ServingLabel(quantity: quantity, unit: canonicalUnit(parts[1]), grams: nil)
        }
        return nil
    }

    private struct ProposalInput {
        let description: String?
        let descriptionWasProvided: Bool
        let label: ServingLabel?
        let quantity: Double?
        let unit: String?
        let explicitGrams: Double?
        let source: String?

        var hasServingChange: Bool {
            quantity != nil || unit != nil || explicitGrams != nil || label != nil
        }

        var suppliesGramFact: Bool { explicitGrams != nil || label?.grams != nil }
    }

    private struct ResolvedProposal {
        let quantity: Double
        let unit: String
        var description: String?
        var grams: Double?
        var ml: Double?
        var mappings: [ServingMapping]
        var establishedGrams: Double? = nil
    }

    static func proposal(_ args: JSONValue, fallback: AssistantServingMetadata? = nil) throws -> AssistantServingMetadata {
        let input = try parseProposal(args)
        // Unrelated updates preserve existing optional values and mappings
        // verbatim, including legacy records with no structured baseline.
        if var fallback, !input.hasServingChange {
            fallback.description = input.description ?? fallback.description
            return fallback
        }

        var resolved = try resolveBasis(input, fallback: fallback)
        if let fallback {
            try reconcileExistingFacts(&resolved, input: input, fallback: fallback)
        }
        try validateLabelAndEvidence(input, resolved: resolved)
        return try buildValidatedMetadata(resolved, input: input, fallback: fallback)
    }

    // MARK: - Phase 1: parse typed input

    private static func parseProposal(_ args: JSONValue) throws -> ProposalInput {
        let description = args["serving_description"]?.stringValue
        let label = parsedLabel(description)
        let quantity = try suppliedNumber(args, key: "serving_quantity")
        let unit = try suppliedUnit(args, key: "serving_unit")
        let grams = args["serving_grams"] == .null ? nil : try suppliedNumber(args, key: "serving_grams")
        let legacyGrams = args["serving_weight_grams"] == .null ? nil : try suppliedNumber(args, key: "serving_weight_grams")
        if let grams, let legacyGrams, !close(grams, legacyGrams) {
            throw AssistantServingError(field: "serving_grams", reason: "conflicts with serving_weight_grams")
        }
        if let label {
            _ = try positive(label.quantity, field: "serving_description")
            if let grams = label.grams { _ = try positive(grams, field: "serving_description") }
        }
        return ProposalInput(description: description, descriptionWasProvided: args["serving_description"] != nil,
                             label: label, quantity: quantity, unit: unit, explicitGrams: grams ?? legacyGrams,
                             source: args["serving_grams_source"]?.stringValue)
    }

    // MARK: - Phase 2: resolve the proposed nutrition basis

    private static func resolveBasis(
        _ input: ProposalInput, fallback: AssistantServingMetadata?
    ) throws -> ResolvedProposal {
        let quantity = try positive(input.quantity ?? input.label?.quantity ?? fallback?.quantity ?? 1,
                                    field: "serving_quantity")
        let unit = canonicalUnit(input.unit ?? input.label?.unit ?? fallback?.unit ?? "serving")
        guard !unit.isEmpty else { throw AssistantServingError(field: "serving_unit", reason: "must not be empty") }

        var grams = input.explicitGrams ?? input.label?.grams
        if let grams, let labelGrams = input.label?.grams, !close(grams, labelGrams) {
            throw AssistantServingError(field: "serving_grams", reason: "conflicts with serving_description")
        }
        // Standard mass and volume are known facts. A food-specific bridge
        // between dimensions is not implied by the choice of unit.
        if let conversion = ServingSize.massConversions[unit] {
            let expected = try positive(quantity * conversion, field: "serving_quantity")
            if let grams, !close(grams, expected) {
                throw AssistantServingError(field: "serving_grams", reason: "must equal the complete \(quantity.formatted()) \(unit) amount (\(expected.formatted()) g)")
            }
            grams = expected
        }
        let ml = try ServingSize.volumeConversions[unit].map {
            try positive(quantity * $0, field: "serving_quantity")
        }
        return ResolvedProposal(quantity: quantity, unit: unit, description: input.description ?? fallback?.description,
                                grams: grams, ml: ml, mappings: fallback?.mappings ?? [])
    }

    // MARK: - Phase 3: reconcile established facts and legacy mappings

    /// Numeric identity is much stricter than the 2% label-rounding rule.
    /// A representation difference such as 0.1 + 0.2 vs 0.3 must not
    /// discard a valid old label; a deliberate 1% quantity change must.
    private static func sameQuantity(_ lhs: Double, _ rhs: Double) -> Bool {
        lhs.isFinite && rhs.isFinite && abs(lhs - rhs) <= max(abs(lhs), abs(rhs)) * 1e-9
    }

    private static func reconcileExistingFacts(
        _ resolved: inout ResolvedProposal, input: ProposalInput, fallback: AssistantServingMetadata
    ) throws {
        let previousUnit = canonicalUnit(fallback.unit ?? "serving")
        let previousQuantity = fallback.quantity ?? 1
        let changedBasis = resolved.unit != previousUnit || !sameQuantity(resolved.quantity, previousQuantity)

        if changedBasis || resolved.grams == nil || resolved.ml == nil || input.suppliesGramFact {
            // Derive a new total from a known old per-unit conversion,
            // never reuse an absolute gram weight for a different basis.
            let oldFactors = try factors(for: fallback)
            if let perNewUnit = oldFactors[resolved.unit] {
                if let oldGrams = oldFactors["g"] {
                    resolved.establishedGrams = resolved.quantity * oldGrams / perNewUnit
                    if resolved.grams == nil { resolved.grams = resolved.establishedGrams }
                }
                if resolved.ml == nil, let oldML = oldFactors["mL"] {
                    resolved.ml = resolved.quantity * oldML / perNewUnit
                }
            } else if changedBasis && (fallback.serving != nil || !resolved.mappings.isEmpty) {
                throw AssistantServingError(field: "serving_unit", reason: "new basis has no established conversion from the existing serving; supply a consistent known serving instead")
            }
        }
        if resolved.unit != previousUnit {
            // The legacy alias means the former base unit, not the new one.
            if previousUnit == "serving", resolved.mappings.contains(where: {
                canonicalUnit($0.from.unit) == "serving" || canonicalUnit($0.to.unit) == "serving"
            }) {
                throw AssistantServingError(field: "serving_unit", reason: "changing the base would reinterpret existing serving aliases; review the saved food's conversions first")
            }
            resolved.mappings = resolved.mappings.map { mapping in
                var result = mapping
                if canonicalUnit(result.from.unit) == "serving" { result.from.unit = previousUnit }
                if canonicalUnit(result.to.unit) == "serving" { result.to.unit = previousUnit }
                return result
            }
        }
        // The old label is not evidence for a different nutrition amount.
        let changedGrams = resolved.grams.flatMap { proposed in resolved.establishedGrams.map { !close($0, proposed) } } == true
        if (changedBasis || changedGrams), !input.descriptionWasProvided {
            resolved.description = nil
        }
    }

    // MARK: - Phase 4: verify label agreement and source evidence

    private static func validateLabelAndEvidence(_ input: ProposalInput, resolved: ResolvedProposal) throws {
        let quantity = resolved.quantity
        let unit = resolved.unit
        let grams = resolved.grams
        let ml = resolved.ml
        if let grams { _ = try positive(grams, field: "serving_grams") }
        if let ml { _ = try positive(ml, field: "serving_quantity") }

        if let label = input.label {
            if label.unit == unit && !close(label.quantity, quantity) {
                throw AssistantServingError(field: "serving_quantity", reason: "conflicts with serving_description")
            }
            if label.unit != unit {
                let labelMass = label.grams ?? ServingSize.massConversions[label.unit].map { label.quantity * $0 }
                let labelVolume = ServingSize.volumeConversions[label.unit].map { label.quantity * $0 }
                let matches = (labelMass.flatMap { mass in grams.map { close(mass, $0) } } == true)
                    || (labelVolume.flatMap { volume in ml.map { close(volume, $0) } } == true)
                guard matches else {
                    throw AssistantServingError(field: "serving_unit", reason: "conflicts with serving_description; use the same nutrition basis")
                }
            }
        }
        if let grams, ServingSize.massConversions[unit] == nil,
           input.explicitGrams != nil, input.label?.grams == nil,
           resolved.establishedGrams.map({ close($0, grams) }) != true {
            // Source is model-supplied context, not independently verified.
            guard let source = input.source,
                  !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AssistantServingError(field: "serving_grams_source", reason: "identify the label, reliable source or user measurement for this food-specific weight; omit the weight if unknown")
            }
        }
    }

    // MARK: - Phase 5: build and validate a complete value draft

    private static func buildValidatedMetadata(
        _ resolved: ResolvedProposal, input: ProposalInput, fallback: AssistantServingMetadata?
    ) throws -> AssistantServingMetadata {
        let unit = resolved.unit
        let quantity = resolved.quantity
        let serving: ServingSize?
        switch (resolved.grams, resolved.ml) {
        case let (grams?, ml?): serving = .both(grams: grams, ml: ml)
        case let (grams?, nil): serving = .mass(grams: grams)
        case let (nil, ml?): serving = .volume(ml: ml)
        case (nil, nil): serving = nil
        }
        var mappings = resolved.mappings
        if let grams = resolved.grams, ServingSize.massConversions[unit] == nil {
            func isDirectGramMapping(_ mapping: ServingMapping) -> Bool {
                let from = resolvedUnit(mapping.from.unit, base: unit)
                let to = resolvedUnit(mapping.to.unit, base: unit)
                return (from == unit && to == "g") || (from == "g" && to == unit)
            }
            if input.suppliesGramFact, resolved.establishedGrams.map({ !close($0, grams) }) == true {
                // An explicit correction replaces only the direct equivalence.
                // Other mappings must still agree with the proposed graph.
                mappings.removeAll(where: isDirectGramMapping)
            }
            if !mappings.contains(where: isDirectGramMapping) {
                mappings.append(.init(from: .init(value: quantity, unit: unit),
                                      to: .init(value: grams, unit: "g")))
            }
        }
        var description = resolved.description
        if description == nil, fallback?.description != nil {
            description = "\(quantity.formatted()) \(unit)"
        }
        let metadata = AssistantServingMetadata(description: description, quantity: quantity, unit: unit,
                                                serving: serving, mappings: mappings)
        _ = try factors(for: metadata)
        return metadata
    }

    private static func resolvedUnit(_ unit: String, base: String) -> String {
        let normalized = canonicalUnit(unit)
        return normalized == "serving" ? base : normalized
    }

    /// Establish how many of each unit equal ONE base unit, validating all
    /// edges (including reverse edges and standard dimension tables). An
    /// inconsistent or disconnected graph is not safe to use for an AI write.
    static func factors(for metadata: AssistantServingMetadata) throws -> [String: Double] {
        let quantity = try positive(metadata.quantity ?? 1, field: "serving_quantity")
        let base = canonicalUnit(metadata.unit ?? "serving")
        guard !base.isEmpty else { throw AssistantServingError(field: "serving_unit", reason: "must not be empty") }

        struct Edge {
            let from: String
            let to: String
            let factor: Double
            let field: String
        }
        var edges: [Edge] = []
        func connect(_ from: String, _ to: String, _ factor: Double, _ field: String) throws {
            guard !from.isEmpty, !to.isEmpty else {
                throw AssistantServingError(field: field, reason: "both units must be nonempty")
            }
            _ = try positive(factor, field: field)
            let reverse = try positive(1 / factor, field: field)
            edges.append(.init(from: from, to: to, factor: factor, field: field))
            edges.append(.init(from: to, to: from, factor: reverse, field: field))
        }
        for (unit, toGrams) in ServingSize.massConversions.sorted(by: { $0.key < $1.key }) {
            try connect(unit, "g", toGrams, "serving_unit")
        }
        for (unit, toML) in ServingSize.volumeConversions.sorted(by: { $0.key < $1.key }) {
            try connect(unit, "mL", toML, "serving_unit")
        }
        if let grams = metadata.serving?.grams {
            try connect(base, "g", try positive(grams, field: "serving_grams") / quantity, "serving_grams")
        }
        if let ml = metadata.serving?.ml {
            try connect(base, "mL", try positive(ml, field: "serving_quantity") / quantity, "serving_quantity")
        }
        for (index, mapping) in metadata.mappings.enumerated() {
            let field = "serving_mappings[\(index)]"
            let from = try positive(mapping.from.value, field: field + ".from")
            let to = try positive(mapping.to.value, field: field + ".to")
            try connect(resolvedUnit(mapping.from.unit, base: base), resolvedUnit(mapping.to.unit, base: base),
                        to / from, field)
        }

        var factors = [base: 1.0]
        var discovered = true
        while discovered {
            discovered = false
            for edge in edges {
                guard let from = factors[edge.from] else { continue }
                let candidate = try positive(from * edge.factor, field: edge.field)
                if let existing = factors[edge.to] {
                    guard close(existing, candidate) else {
                        throw AssistantServingError(field: edge.field, reason: "contradictory conversion between \(edge.from) and \(edge.to)")
                    }
                } else {
                    factors[edge.to] = candidate
                    discovered = true
                }
            }
        }
        for (index, mapping) in metadata.mappings.enumerated() {
            guard factors[resolvedUnit(mapping.from.unit, base: base)] != nil,
                  factors[resolvedUnit(mapping.to.unit, base: base)] != nil else {
                throw AssistantServingError(field: "serving_mappings[\(index)]", reason: "mapping has no conversion path to the nutrition basis")
            }
        }
        return factors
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
        let unit = try suppliedUnit(args, key: "unit") ?? canonicalUnit(metadata.unit ?? "serving")
        let graph = try factors(for: metadata)
        // Match the selectable conversion path of the current serving picker.
        // Normalize aliases for the calculation, without rewriting saved data.
        let baseUnit = canonicalUnit(metadata.unit ?? "serving")
        let mappings = metadata.mappings.map { mapping in
            ServingMapping(from: .init(value: mapping.from.value, unit: canonicalUnit(mapping.from.unit)),
                           to: .init(value: mapping.to.value, unit: canonicalUnit(mapping.to.unit)))
        }
        let converter = ServingConverter(calories: food.calories, protein: food.protein,
                                         carbs: food.carbs, fat: food.fat, quantity: baseQuantity,
                                         unit: baseUnit, serving: metadata.serving, mappings: mappings)
        guard converter.availableUnits.contains(unit),
              let conversion = converter.conversionFactor(for: unit),
              conversion.isFinite, conversion > 0, let expected = graph[unit], close(conversion, expected) else {
            let supported = converter.availableUnits.filter { candidate in
                guard let factor = converter.conversionFactor(for: candidate),
                      let expected = graph[candidate] else { return false }
                return factor > 0 && close(factor, expected)
            }.joined(separator: ", ")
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
