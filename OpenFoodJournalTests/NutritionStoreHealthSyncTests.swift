import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct NutritionStoreHealthSyncTests {
    @Test
    func journalMutationBoundarySchedulesHealthSyncForCreateEditMoveAndDelete() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: NutritionEntry.self,
            DailyLog.self,
            SavedFood.self,
            configurations: configuration
        )
        // One spy per operation. A delayed duplicate cannot stand in for the next sync.
        @MainActor func makeStore() -> (NutritionStore, TestChatHealth) {
            let spy = TestChatHealth()
            spy.isNutritionSyncEnabled = true
            return (NutritionStore(
                modelContext: container.mainContext,
                healthSyncer: spy,
                isHealthSyncEnabled: { spy.isNutritionSyncEnabled }
            ), spy)
        }
        let entry = NutritionEntry(
            name: "Centralized Mutation",
            calories: 200,
            protein: 10,
            carbs: 20,
            fat: 8
        )

        let entryID = entry.id
        let (createStore, createSpy) = makeStore()
        try #require(createStore.log(entry, to: Date(timeIntervalSince1970: 1_721_433_600)))
        try await waitForMutation(createSpy)
        try #require(createSpy.syncedEntryIDs == [entryID], "Create")
        try #require(createSpy.deletedEntryIDs.isEmpty, "Create")

        let (editStore, editSpy) = makeStore()
        entry.calories = 250
        try #require(editStore.saveEntry(entry))
        try await waitForMutation(editSpy)
        try #require(editSpy.syncedEntryIDs == [entryID], "Edit")
        try #require(editSpy.deletedEntryIDs.isEmpty, "Edit")

        let (moveStore, moveSpy) = makeStore()
        moveStore.moveEntry(entry, to: Date(timeIntervalSince1970: 1_721_520_000))
        try await waitForMutation(moveSpy)
        try #require(moveSpy.syncedEntryIDs == [entryID], "Move")
        try #require(moveSpy.deletedEntryIDs.isEmpty, "Move")

        let (deleteStore, deleteSpy) = makeStore()
        deleteStore.delete(entry)
        try await waitForMutation(deleteSpy)
        try #require(deleteSpy.deletedEntryIDs == [entryID], "Delete")
        try #require(deleteSpy.syncedEntryIDs.isEmpty, "Delete")

        #expect(deleteStore.fetchAllEntries().isEmpty)
    }

    @Test
    func healthSyncRemainsOffWhenTheUserHasDisabledIt() async throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: NutritionEntry.self,
            DailyLog.self,
            SavedFood.self,
            configurations: configuration
        )
        let health = TestChatHealth()
        let store = NutritionStore(
            modelContext: container.mainContext,
            healthSyncer: health,
            isHealthSyncEnabled: { false }
        )
        let entry = NutritionEntry(
            name: "Local Only",
            calories: 250,
            protein: 12,
            carbs: 30,
            fat: 9
        )

        store.log(entry, to: Date(timeIntervalSince1970: 1_721_433_600))
        await yieldForScheduledMutations()

        #expect(store.fetchAllEntries().map(\.id) == [entry.id])
        #expect(health.syncedEntryIDs.isEmpty)
        #expect(health.deletedEntryIDs.isEmpty)
    }

    @Test
    func pendingHealthReconciliationUsesPersistedSyncState() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: NutritionEntry.self,
            DailyLog.self,
            configurations: configuration
        )
        let store = NutritionStore(modelContext: container.mainContext)
        let entry = NutritionEntry(
            name: "Pending Export",
            calories: 149,
            protein: 22,
            carbs: 0,
            fat: 6
        )

        store.log(entry, to: Date(timeIntervalSince1970: 1_721_433_600))
        #expect(store.entriesNeedingHealthSync().map(\.id) == [entry.id])

        entry.healthKitSyncStatus = .synced
        entry.healthKitLastWriteHash = entry.healthKitWriteHash
        try container.mainContext.save()

        #expect(store.entriesNeedingHealthSync().isEmpty)
    }

    // Wait for either callback. Each caller checks both arrays before resetting the spy.
    private func waitForMutation(_ health: TestChatHealth) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while health.syncedEntryIDs.isEmpty && health.deletedEntryIDs.isEmpty {
            if ContinuousClock.now >= deadline { break }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func yieldForScheduledMutations() async {
        for _ in 0..<10 {
            await Task.yield()
        }
    }
}
