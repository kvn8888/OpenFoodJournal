// OpenFoodJournal — Local tracked-container mutations
import CryptoKit
import Foundation
import SwiftData

struct ContainerFailure: LocalizedError {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { reason }
}

extension TrackedContainer {
    // Stable, domain-separated UUIDv8. Both record types already preserve their
    // UUIDs through backup and sync. Legacy random entry IDs are never matched.
    var weighInEntryID: UUID {
        let key = "OpenFoodJournal/weigh-in/v1/" + id.uuidString
        var bytes = Array(SHA256.hash(data: Data(key.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x80
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: bytes.withUnsafeBytes { $0.loadUnaligned(as: uuid_t.self) })
    }
}

extension NutritionStore {
    func selectedContainer(_ id: UUID) throws -> TrackedContainer {
        let rows = try modelContext.fetch(FetchDescriptor<TrackedContainer>(
            predicate: #Predicate { $0.id == id }
        ))
        guard rows.count == 1, let row = rows.first else {
            throw ContainerFailure("Container missing or ambiguous. List containers and ask which one.")
        }
        return row
    }

    func weighInEntry(for row: TrackedContainer) throws -> NutritionEntry? {
        let id = row.weighInEntryID
        let entries = try modelContext.fetch(FetchDescriptor<NutritionEntry>(
            predicate: #Predicate { $0.id == id }
        ))
        guard entries.count == (row.isActive ? 0 : 1) else {
            throw ContainerFailure("No unambiguous journal link. Legacy, missing or conflicting entries cannot be corrected.")
        }
        return entries.first
    }

    // Flush unrelated pending edits before this synchronous main-actor write.
    // No suspension or intermediate save between the two local mutations.
    func containerWrite(_ mutation: () throws -> Bool) throws {
        if modelContext.hasChanges { try modelContext.save() }
        do {
            guard try mutation() else { throw ContainerFailure("Could not save the container change.") }
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    @discardableResult
    func recordWeight(
        id: UUID, final: Double, correcting previous: Double? = nil,
        meal: MealType, date: Date
    ) throws -> NutritionEntry {
        let row = try selectedContainer(id)
        guard row.canComplete(at: final), row.gramsPerServing.isFinite, row.gramsPerServing > 0 else {
            throw ContainerFailure("Invalid ending weight or grams per serving.")
        }
        let linked = try weighInEntry(for: row)
        if let linked, row.finalWeight == final { return linked }
        guard previous == row.finalWeight else {
            throw ContainerFailure("Weight changed. List containers again before correcting it.")
        }
        var result: NutritionEntry?
        try containerWrite {
            row.finalWeight = final
            guard let draft = row.toNutritionEntry(mealType: meal),
                  let grams = row.consumedGrams, let servings = row.consumedServings,
                  [servings, draft.calories, draft.protein, draft.carbs, draft.fat].allSatisfy({ $0.isFinite }),
                  draft.micronutrients.values.allSatisfy({ $0.value.isFinite }) else {
                throw ContainerFailure("Could not calculate nutrition.")
            }
            let entry = linked ?? draft
            entry.servingCount = servings
            entry.servingQuantity = grams
            entry.servingUnit = "g"
            entry.serving = .mass(grams: row.gramsPerServing)
            result = entry
            if linked != nil {
                entry.calories = draft.calories
                entry.protein = draft.protein
                entry.carbs = draft.carbs
                entry.fat = draft.fat
                entry.micronutrients = draft.micronutrients
                return saveEntry(entry)
            }
            row.completedDate = .now
            entry.id = row.weighInEntryID
            return log(entry, to: date)
        }
        guard let result else { throw ContainerFailure("Missing journal entry.") }
        return result
    }
}
