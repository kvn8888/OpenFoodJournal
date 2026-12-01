// Shared spellings for standard units and common portion labels.
// AGPL-3.0 License

import Foundation

enum ServingUnitCatalog {
    private struct Group {
        let canonical: String
        let aliases: [String]
        // Siri's free-form parser must not start treating food names such as
        // "egg salad" as unit prefixes merely because we normalize egg/eggs.
        var spokenPrefix = true
    }

    private static let groups: [Group] = [
        .init(canonical: "g", aliases: ["gram", "grams"]),
        .init(canonical: "kg", aliases: ["kilogram", "kilograms"]),
        .init(canonical: "oz", aliases: ["ounce", "ounces"]),
        .init(canonical: "lb", aliases: ["lbs", "pound", "pounds"]),
        .init(canonical: "mL", aliases: ["milliliter", "milliliters", "millilitre", "millilitres"]),
        .init(canonical: "L", aliases: ["liter", "liters", "litre", "litres"]),
        .init(canonical: "cup", aliases: ["cups"]),
        .init(canonical: "tbsp", aliases: ["tablespoon", "tablespoons"]),
        .init(canonical: "tsp", aliases: ["teaspoon", "teaspoons"]),
        .init(canonical: "fl oz", aliases: ["fluid ounce", "fluid ounces"]),
        .init(canonical: "serving", aliases: ["servings"]),
        .init(canonical: "slice", aliases: ["slices"]),
        .init(canonical: "piece", aliases: ["pieces"]),
        .init(canonical: "pie", aliases: ["pies"]),
        .init(canonical: "scoop", aliases: ["scoops"]),
        .init(canonical: "bar", aliases: ["bars"], spokenPrefix: false),
        .init(canonical: "egg", aliases: ["eggs"], spokenPrefix: false),
        .init(canonical: "cookie", aliases: ["cookies"], spokenPrefix: false),
        .init(canonical: "bottle", aliases: ["bottles"], spokenPrefix: false),
        .init(canonical: "can", aliases: ["cans"], spokenPrefix: false),
        .init(canonical: "bowl", aliases: ["bowls"], spokenPrefix: false),
    ]

    private static let aliases: [String: Group] = Dictionary(uniqueKeysWithValues:
        groups.flatMap { group in
            ([group.canonical] + group.aliases).map { (lookupKey($0), group) }
        }
    )

    private static func lookupKey(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Preserve unknown custom-unit identifiers (except surrounding space);
    /// known aliases normalize to the same key without rewriting stored data.
    static func canonical(_ unit: String) -> String {
        aliases[lookupKey(unit)]?.canonical ?? unit.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func normalizedForSpeech(_ unit: String) -> String {
        aliases[lookupKey(unit)]?.canonical ?? lookupKey(unit)
    }

    static func knownSpokenPrefix(_ unit: String) -> String? {
        guard let group = aliases[lookupKey(unit)], group.spokenPrefix else { return nil }
        return group.canonical
    }

    /// The legacy mapping endpoint "serving" aliases the food's base unit.
    /// A *requested* serving is different: Siri handles a complete baseline
    /// amount when no explicit selectable serving unit is available.
    static func mappingUnit(_ unit: String, base: String) -> String {
        let normalized = canonical(unit)
        return normalized == "serving" ? canonical(base) : normalized
    }
}
