// One weighted graph for serving conversion and validation.
// AGPL-3.0 License

import Foundation

struct ServingConversionGraph {
    nonisolated struct ValidationError: LocalizedError, Sendable {
        let field: String
        let reason: String
        var errorDescription: String? { "\(field): \(reason)" }
    }

    fileprivate enum EdgeKind { case standard, density, mapping, basis }
    private struct Edge {
        let from: String
        let to: String
        let factor: Double
        let kind: EdgeKind
        let field: String
    }

    // Retain the existing converter's precedence when a rounded mapping and
    // structured serving both offer a path. Consistency is checked separately
    // against every edge of this same graph, not a second converter.
    fileprivate enum Route: Hashable {
        case root, standard, directMapping, mappedStandard, basis, composed

        func appending(_ kind: EdgeKind) -> Self {
            switch (self, kind) {
            case (.root, .standard), (.root, .density),
                 (.standard, .standard), (.standard, .density): .standard
            case (.root, .mapping): .directMapping
            case (.directMapping, .standard), (.mappedStandard, .standard): .mappedStandard
            case (.root, .basis), (.basis, .standard): .basis
            default: .composed
            }
        }

        func priority(hasStructuredServing: Bool) -> Int {
            switch self {
            case .root: 0
            case .standard: hasStructuredServing ? 1 : 7
            case .directMapping: 2
            case .mappedStandard: 3
            case .basis: 4
            case .composed: 6
            }
        }
    }

    fileprivate struct Path {
        let route: Route
        let factor: Double
    }

    struct Resolution {
        fileprivate let paths: [String: Path]
        fileprivate let hasStructuredServing: Bool

        /// All known factors, including canonical dimensions useful for
        /// resolving a proposed change of serving basis.
        var factors: [String: Double] { paths.mapValues(\.factor) }

        /// A pure standard conversion without serving metadata alone did not
        /// establish a selectable legacy conversion. Keep that contract;
        /// mapping paths and explicit structured servings are usable.
        fileprivate func conversionFactor(for unit: String, allowsComposed: Bool) -> Double? {
            guard let path = paths[ServingUnitCatalog.canonical(unit)],
                  hasStructuredServing || path.route != .standard,
                  allowsComposed || path.route != .composed else { return nil }
            return path.factor
        }

        /// Callers receive this resolution only from validatedResolution().
        func conversionFactor(for unit: String) -> Double? {
            conversionFactor(for: unit, allowsComposed: true)
        }
    }

    let availableUnits: [String]
    private let resolution: Resolution
    private let invalid: ValidationError?

    init(quantity: Double, unit: String, serving: ServingSize?, mappings: [ServingMapping]) {
        let base = ServingUnitCatalog.canonical(unit)
        var choices = Set(serving?.availableUnits ?? [])
        choices.insert(unit)
        var edges: [Edge] = []
        var endpoints: [(from: String, to: String, field: String)] = []
        var invalid: ValidationError?
        func reject(_ field: String, _ reason: String) {
            if invalid == nil { invalid = .init(field: field, reason: reason) }
        }
        func positive(_ value: Double) -> Bool { value.isFinite && value > 0 }
        func connect(
            _ from: String, _ to: String, _ factor: Double, _ kind: EdgeKind, _ field: String,
            reverse: Double? = nil
        ) {
            guard !from.isEmpty, !to.isEmpty else {
                reject(field, "both units must be nonempty"); return
            }
            let inverse = reverse ?? 1 / factor
            guard positive(factor), positive(inverse) else {
                reject(field, "must be a positive finite number"); return
            }
            edges.append(Edge(from: from, to: to, factor: factor, kind: kind, field: field))
            edges.append(Edge(from: to, to: from, factor: inverse, kind: kind, field: field))
        }
        if !positive(quantity) { reject("serving_quantity", "must be a positive finite number") }
        if base.isEmpty { reject("serving_unit", "must not be empty") }
        if let grams = serving?.grams, !positive(grams) { reject("serving_grams", "must be a positive finite number") }
        if let ml = serving?.ml, !positive(ml) { reject("serving_quantity", "must be a positive finite number") }

        // ServingSize owns the standard factors and density math. Even
        // without structured data, include same-dimension facts so strict
        // validation can reject e.g. 1 oz = 100 g.
        let standardUnits = ServingSize.massUnits + ServingSize.volumeUnits
        let standardServing = serving ?? .mass(grams: 1)
        for (index, from) in standardUnits.enumerated() {
            for to in standardUnits.dropFirst(index + 1) {
                guard let factor = standardServing.convert(1, from: from, to: to),
                      let reverse = standardServing.convert(1, from: to, to: from) else { continue }
                let sameDimension = (ServingSize.massConversions[from] != nil) == (ServingSize.massConversions[to] != nil)
                connect(from, to, factor, sameDimension ? .standard : .density, "serving_unit", reverse: reverse)
            }
        }
        for (index, mapping) in mappings.enumerated() {
            choices.insert(mapping.from.unit)
            choices.insert(mapping.to.unit)
            let field = "serving_mappings[\(index)]"
            let from = ServingUnitCatalog.mappingUnit(mapping.from.unit, base: base)
            let to = ServingUnitCatalog.mappingUnit(mapping.to.unit, base: base)
            endpoints.append((from, to, field))
            guard positive(mapping.from.value) else {
                reject(field + ".from", "must be a positive finite number"); continue
            }
            guard positive(mapping.to.value) else {
                reject(field + ".to", "must be a positive finite number"); continue
            }
            connect(from, to, mapping.to.value / mapping.from.value, .mapping, field,
                    reverse: mapping.from.value / mapping.to.value)
        }
        if let grams = serving?.grams { connect(base, "g", grams / quantity, .basis, "serving_grams") }
        if let ml = serving?.ml { connect(base, "mL", ml / quantity, .basis, "serving_quantity") }

        self.availableUnits = choices.sorted()
        let resolution = Self.resolve(base: base, edges: edges, structured: serving != nil)
        self.resolution = resolution
        self.invalid = invalid ?? Self.validationIssue(resolution: resolution, edges: edges, mappingEndpoints: endpoints)
    }

    private struct Visit: Hashable {
        let unit: String
        let route: Route
    }

    /// Visit a unit at most once per route kind (the number of route kinds is
    /// fixed). Keeping route kinds separate allows a declared mapping to win
    /// over a weaker canonical-bridge shortcut without losing transitive paths.
    private static func resolve(base: String, edges: [Edge], structured: Bool) -> Resolution {
        let adjacency = Dictionary(grouping: edges, by: \.from)
        let root = Visit(unit: base, route: .root)
        var visited: Set<Visit> = [root]
        var pending: [(visit: Visit, factor: Double)] = [(root, 1)]
        var best = [base: Path(route: .root, factor: 1)]
        var index = 0
        while index < pending.count {
            let current = pending[index]
            index += 1
            for edge in adjacency[current.visit.unit] ?? [] {
                guard edge.to != base, edge.from != edge.to else { continue }
                let factor = current.factor * edge.factor
                guard factor.isFinite, factor > 0 else { continue }
                let route = current.visit.route.appending(edge.kind)
                let visit = Visit(unit: edge.to, route: route)
                guard visited.insert(visit).inserted else { continue }
                pending.append((visit, factor))
                if let existing = best[edge.to],
                   existing.route.priority(hasStructuredServing: structured) <= route.priority(hasStructuredServing: structured) {
                    continue
                }
                best[edge.to] = Path(route: route, factor: factor)
            }
        }
        return Resolution(paths: best, hasStructuredServing: structured)
    }

    /// Legacy display keeps its existing paths for inconsistent records; only
    /// a consistent graph may expose additional chained mapping conversions.
    func conversionFactor(for unit: String) -> Double? {
        resolution.conversionFactor(for: unit, allowsComposed: invalid == nil)
    }

    /// Strict Assistant writes must fail for malformed, disconnected or
    /// contradictory metadata, before any approval or mutation.
    func validatedResolution() throws -> Resolution {
        if let invalid { throw invalid }
        return resolution
    }

    private static func validationIssue(
        resolution: Resolution,
        edges: [Edge],
        mappingEndpoints: [(from: String, to: String, field: String)]
    ) -> ValidationError? {
        let factors = resolution.factors
        for edge in edges {
            guard let from = factors[edge.from] else { continue }
            let candidate = from * edge.factor
            guard candidate.isFinite, candidate > 0, let to = factors[edge.to] else {
                return ValidationError(field: edge.field, reason: "must produce a positive finite conversion")
            }
            guard Self.equivalent(candidate, to) else {
                return ValidationError(field: edge.field, reason: "contradictory conversion between \(edge.from) and \(edge.to)")
            }
        }
        for mapping in mappingEndpoints {
            guard factors[mapping.from] != nil, factors[mapping.to] != nil else {
                return ValidationError(field: mapping.field, reason: "mapping has no conversion path to the nutrition basis")
            }
        }
        return nil
    }

    /// Permit ordinary published-label rounding (e.g. 1 oz = 28 g).
    static func equivalent(_ lhs: Double, _ rhs: Double) -> Bool {
        lhs.isFinite && rhs.isFinite &&
            abs(lhs - rhs) <= max(abs(lhs), abs(rhs)) * 0.02
    }
}
