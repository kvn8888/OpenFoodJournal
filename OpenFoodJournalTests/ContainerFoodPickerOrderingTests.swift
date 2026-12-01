import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct ContainerFoodPickerOrderingTests {
    private let date = Date(timeIntervalSince1970: 10_000)

    private func food(_ name: String, offset: Double, id: Int) -> SavedFood {
        SavedFood(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", id))!,
                  name: name, createdAt: date.addingTimeInterval(offset),
                  calories: 100, protein: 5, carbs: 15, fat: 2)
    }

    private func container(_ food: SavedFood, start: Double, completion: Double? = nil) -> TrackedContainer {
        let container = TrackedContainer.from(food, startWeight: 100, gramsPerServing: 20)
        container.startDate = date.addingTimeInterval(start)
        if let completion {
            container.finalWeight = 90
            container.completedDate = date.addingTimeInterval(completion)
        }
        return container
    }

    @Test func newlySavedAndGloballyUsedFoodsAreSeparateFromContainerActivity() {
        let newlySaved = food("New", offset: 10, id: 1)
        let recentlyTracked = food("Tracked", offset: -20, id: 2)
        let completed = food("Completed", offset: -30, id: 3)
        let recentlyLogged = food("Logged", offset: -100, id: 4)
        recentlyLogged.markLoggedForFoodBank(now: date.addingTimeInterval(5))
        let foods = [recentlyTracked, completed, recentlyLogged, newlySaved]
        let history = [container(recentlyTracked, start: 3), container(completed, start: -500, completion: 4),
                       container(recentlyTracked, start: -10)]
        #expect(ContainerFoodPickerOrdering.allFoods(foods, searchText: "").map(\.id) ==
                [newlySaved.id, recentlyLogged.id, recentlyTracked.id, completed.id])
        #expect(ContainerFoodPickerOrdering.recentFoods(foods, containers: history).map(\.id) ==
                [completed.id, recentlyTracked.id])
        #expect(ContainerFoodPickerOrdering.recentFoods(foods, containers: []).isEmpty)
    }

    @Test func stableTiesMissingLinksLimitAndExistingSearchScope() {
        let foods = (1...10).reversed().map { food("Food \($0)", offset: 0, id: $0) }
        let missing = food("Deleted", offset: 100, id: 20)
        let history = foods.map { container($0, start: 0) } + [container(missing, start: 100)]
        let sorted = ContainerFoodPickerOrdering.allFoods(foods, searchText: "")
        #expect(sorted.map(\.id) == foods.reversed().map(\.id))
        #expect(ContainerFoodPickerOrdering.recentFoods(foods, containers: history).map(\.id) ==
                Array(sorted.prefix(8)).map(\.id))
        #expect(ContainerFoodPickerOrdering.allFoods(foods, searchText: "food 1").map(\.name) ==
                ["Food 1", "Food 10"])
    }

    @Test func successfulLinkedJournalLogChangesGlobalOrderWithoutContainerHistory() throws {
        let harness = try ChatTestHarness()
        let newest = food("New", offset: 10, id: 1)
        let old = food("Old", offset: -500, id: 2)
        harness.context.insert(newest)
        harness.context.insert(old)
        let foods = [old, newest]
        #expect(ContainerFoodPickerOrdering.allFoods(foods, searchText: "").first?.id == newest.id)
        let entry = old.toNutritionEntry()
        #expect(harness.nutritionStore.log(entry, to: date))
        #expect(ContainerFoodPickerOrdering.allFoods(foods, searchText: "").first?.id == old.id)
        #expect(ContainerFoodPickerOrdering.recentFoods(foods, containers: []).isEmpty)
    }
}
