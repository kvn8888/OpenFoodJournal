// OpenFoodJournal — Assistant container review and execution
import Foundation
import SwiftData

@MainActor
struct AssistantContainerAction {
    let review: ChatPermissionRequest
    let perform: () throws -> JSONValue

    static func prepare(_ name: String, args: JSONValue, store: NutritionStore) throws -> Self? {
        let context = store.modelContext
        func request(_ title: String, _ details: [String]) -> ChatPermissionRequest {
            ChatPermissionRequest(toolName: name, title: title, detailLines: details, calculatorDraft: nil)
        }
        func identifier(_ field: String) throws -> UUID {
            guard let value = args[field]?.stringValue, let id = UUID(uuidString: value) else {
                throw ContainerFailure("Ask the user to select one match. A full \(field) UUID is required.")
            }
            return id
        }

        switch name {
        case "start_container":
            let id = try identifier("food_id")
            let foods = try context.fetch(FetchDescriptor<SavedFood>(predicate: #Predicate { $0.id == id }))
            guard foods.count == 1, let food = foods.first, food.kind != .calculator else {
                throw ContainerFailure("Select one existing saved food with fixed nutrition.")
            }
            let known = ContainerServingWeight.grams(for: food)
            guard let start = args["start_g"]?.doubleValue,
                  let grams = known ?? args["grams_per_serving"]?.doubleValue,
                  ContainerWeightAction.enterWeight(initialGrossWeight: start, gramsPerServing: grams) != nil else {
                throw ContainerFailure("Ask for positive gross grams and, if unknown, grams per full serving.")
            }
            let review = request("Start Tracking", [
                food.name + (food.brand.map { " (\($0))" } ?? ""),
                "\(start) g gross · \(grams) g per serving", "No journal entry will be added."
            ])
            return Self(review: review) {
                let row = TrackedContainer.from(food, startWeight: start, gramsPerServing: grams)
                try store.containerWrite {
                    context.insert(row)
                    return store.save(mirrorReason: "container_started")
                }
                return value(row)
            }

        case "record_container_weight", "delete_container":
            let id = try identifier("container_id")
            let row = try store.selectedContainer(id)
            var lines = [
                row.foodName + (row.foodBrand.map { " (\($0))" } ?? ""),
                "Started \(row.startDate.formatted()) at \(row.startWeight) g",
                "Container \(id.uuidString)"
            ]
            if let old = row.finalWeight { lines.append("Final weight · \(old) g") }
            if name == "delete_container" {
                lines.append("Remove only this tracking record. Keep any journal entry. Further weight corrections will be unavailable.")
                return Self(review: request("Delete Container?", lines)) {
                    try store.containerWrite {
                        context.delete(row)
                        return store.save(mirrorReason: "container_deleted")
                    }
                    return .object(["deleted_container_id": .string(id.uuidString), "journal_unchanged": .bool(true)])
                }
            }
            let previous = args["previous_final_g"]?.doubleValue
            guard let final = args["final_g"]?.doubleValue, row.canComplete(at: final),
                  row.gramsPerServing.isFinite, row.gramsPerServing > 0,
                  let consumed = row.weightCalculation(endingAt: final).consumedFoodWeight else {
                throw ContainerFailure("Use a nonnegative final weight below start and at or above any tare.")
            }
            let linked = try store.weighInEntry(for: row)
            let retry = row.finalWeight == final
            guard retry || row.finalWeight == previous else {
                throw ContainerFailure("List containers again. A correction requires the current previous_final_g.")
            }
            let meal = linked?.mealType ?? MealTimeSettings().mealType()
            let date = Date.now
            lines.append("End at \(final) g · \(consumed) g consumed")
            if let linked {
                lines.append(retry ? "Already recorded. No changes." :
                    "Replace portion and nutrients in \(linked.name) (\(linked.timestamp.formatted()), \(meal.rawValue)), including manual nutrition edits.")
            } else {
                lines.append("Add one journal entry for \(date.formatted(date: .abbreviated, time: .omitted)), \(meal.rawValue).")
            }
            return Self(review: request(linked == nil ? "Complete Container" : "Review Weigh-In", lines)) {
                let entry = try store.recordWeight(id: id, final: final, correcting: previous, meal: meal, date: date)
                return .object([
                    "container": value(row), "entry_id": .string(entry.id.uuidString),
                    "journal_effect": .string(retry ? "unchanged" : linked == nil ? "added" : "updated")
                ])
            }
        default:
            return nil
        }
    }

    static func list(in context: ModelContext) throws -> JSONValue {
        let rows = try context.fetch(FetchDescriptor<TrackedContainer>(
            sortBy: [SortDescriptor(\TrackedContainer.startDate, order: .reverse)]
        ))
        return .object(["containers": .array(rows.map { value($0) })])
    }

    private static func value(_ row: TrackedContainer) -> JSONValue {
        .object([
            "container_id": .string(row.id.uuidString), "name": .string(row.foodName),
            "brand": row.foodBrand.map(JSONValue.string) ?? .null,
            "status": .string(row.isActive ? "active" : "completed"),
            "started": .string(row.startDate.ISO8601Format()),
            "completed": row.completedDate.map { .string($0.ISO8601Format()) } ?? .null,
            "start_g": .number(row.startWeight), "tare_g": row.tareWeight.map(JSONValue.number) ?? .null,
            "final_g": row.finalWeight.map(JSONValue.number) ?? .null,
            "consumed_g": row.consumedGrams.map(JSONValue.number) ?? .null
        ])
    }
}
