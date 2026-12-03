import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct ShelfExpiryTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    private func food(lastUsed: Date, name: String = "Oats") -> SavedFood {
        SavedFood(name: name, createdAt: lastUsed, calories: 150, protein: 5, carbs: 27, fat: 3)
    }

    @Test func pinningAnOldFoodStartsFreshWithoutChangingLastUsed() {
        let oldDate = now.addingTimeInterval(-20 * day)
        let food = food(lastUsed: oldDate)
        #expect(food.setShelfMembership(true, now: now))
        #expect(food.lastUsedAt == oldDate)
        #expect(food.shelfAddedAt == now)
        #expect(food.isAvailableOnShelf(at: now.addingTimeInterval(7 * day - 1)))
        #expect(!food.isAvailableOnShelf(at: now.addingTimeInterval(7 * day)))
        #expect(!food.setShelfMembership(true, now: now.addingTimeInterval(day)))
        #expect(food.shelfAddedAt == now)

        #expect(food.expireShelfMembership(now: now.addingTimeInterval(7 * day)))
        #expect(!food.isOnShelf)
        #expect(food.shelfAddedAt == nil)
        #expect(!food.expireShelfMembership(now: now.addingTimeInterval(8 * day)))
        let repinDate = now.addingTimeInterval(8 * day)
        #expect(food.setShelfMembership(true, now: repinDate))
        #expect(food.shelfAddedAt == repinDate)
        #expect(food.lastUsedAt == oldDate)
        #expect(food.setShelfMembership(false, now: repinDate))
        #expect(!food.isOnShelf)
        #expect(food.shelfAddedAt == nil)
    }

    @Test func loggingRenewsAnActiveShelfButDoesNotResurrectAnExpiredOne() {
        let food = food(lastUsed: now)
        food.setShelfMembership(true, now: now)
        let useDate = now.addingTimeInterval(6 * day)
        food.markLoggedForFoodBank(now: useDate)
        #expect(food.lastUsedAt == useDate)
        #expect(food.isAvailableOnShelf(at: now.addingTimeInterval(12 * day)))
        let expiryDate = now.addingTimeInterval(13 * day)
        #expect(!food.isAvailableOnShelf(at: expiryDate))

        // A log arriving between the deadline and the cleanup pass is a new
        // use, not implicit Shelf membership.
        food.markLoggedForFoodBank(now: expiryDate)
        #expect(food.lastUsedAt == expiryDate)
        #expect(!food.isOnShelf)
        #expect(food.shelfAddedAt == nil)
    }

    @Test func legacyPinsUseLastUsedAndArchiveRestoreDoesNotRepinExpiredFood() {
        let recent = food(lastUsed: now.addingTimeInterval(-6 * day))
        recent.isOnShelf = true
        #expect(recent.shelfAddedAt == nil)
        #expect(recent.isAvailableOnShelf(at: now))
        let old = food(lastUsed: now.addingTimeInterval(-7 * day))
        old.isOnShelf = true
        #expect(!old.isAvailableOnShelf(at: now))
        old.restoreFromFoodBankArchive(now: now)
        #expect(!old.isOnShelf)
        #expect(old.lastUsedAt == now)
    }

    @Test func cleanupPersistsOnlyExpiredPinsAndPreservesSavedFoods() throws {
        let container = try ModelContainer(
            for: DailyLog.self, NutritionEntry.self, SavedFood.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = container.mainContext
        let store = NutritionStore(modelContext: context)
        let expired = food(lastUsed: now.addingTimeInterval(-8 * day), name: "Expired")
        expired.isOnShelf = true // legacy row
        let expiredDate = expired.lastUsedAt
        let veryOld = food(lastUsed: now.addingTimeInterval(-20 * day), name: "Old Shelf")
        veryOld.setShelfMembership(true, now: now.addingTimeInterval(-7 * day))
        let archivedDate = now.addingTimeInterval(-day)
        veryOld.archiveForFoodBank(now: archivedDate)
        let recent = food(lastUsed: now.addingTimeInterval(-6 * day), name: "Recent")
        recent.isOnShelf = true
        let newPin = food(lastUsed: now.addingTimeInterval(-20 * day), name: "Repinned")
        newPin.setShelfMembership(true, now: now)
        let offShelf = food(lastUsed: now.addingTimeInterval(-20 * day), name: "Unpinned")
        let foods = [expired, veryOld, recent, newPin, offShelf]
        foods.forEach { context.insert($0) }
        try context.save()

        #expect(store.expireUnusedShelfFoods(now: now) == 2)
        #expect(store.changeCount == 1)
        #expect(store.expireUnusedShelfFoods(now: now) == 0)
        #expect(store.changeCount == 1)
        let reloaded = try ModelContext(container).fetch(FetchDescriptor<SavedFood>())
        #expect(reloaded.count == foods.count)
        let savedExpired = try #require(reloaded.first { $0.id == expired.id })
        #expect(!savedExpired.isOnShelf)
        #expect(savedExpired.lastUsedAt == expiredDate)
        #expect(savedExpired.archivedAt == nil)
        #expect(savedExpired.calories == expired.calories)
        let savedOld = try #require(reloaded.first { $0.id == veryOld.id })
        #expect(!savedOld.isOnShelf)
        #expect(savedOld.shelfAddedAt == nil)
        #expect(savedOld.archivedAt == archivedDate)
        #expect(Set(reloaded.filter(\.isOnShelf).map(\.id)) == Set([recent.id, newPin.id]))
    }

    @Test func successfulLinkedJournalLogRefreshesShelfUsingRealTimeNotJournalDate() throws {
        let container = try ModelContainer(
            for: DailyLog.self, NutritionEntry.self, SavedFood.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = container.mainContext
        let store = NutritionStore(modelContext: context)
        let before = Date.now
        let oldPin = before.addingTimeInterval(-6 * day)
        let food = food(lastUsed: oldPin)
        food.setShelfMembership(true, now: oldPin)
        context.insert(food)
        try context.save()
        #expect(store.log(food.toNutritionEntry(), to: before.addingTimeInterval(-30 * day)))
        #expect(food.lastUsedAt >= before)
        #expect(food.isAvailableOnShelf(at: before.addingTimeInterval(6 * day)))
        #expect(food.shelfAddedAt == oldPin)
    }

    @Test func backupRoundTripsPinDateAndDecodesLegacyMissingPinDate() throws {
        let food = food(lastUsed: now.addingTimeInterval(-20 * day))
        food.setShelfMembership(true, now: now)
        let data = try JSONEncoder().encode(SavedFoodRecord(food))
        let record = try JSONDecoder().decode(SavedFoodRecord.self, from: data)
        let restored = record.makeModel()
        #expect(restored.shelfAddedAt == now)
        #expect(restored.lastUsedAt == food.lastUsedAt)
        #expect(restored.isAvailableOnShelf(at: now))
        let existing = self.food(lastUsed: now)
        record.apply(to: existing)
        #expect(existing.shelfAddedAt == now)
        #expect(existing.isAvailableOnShelf(at: now))

        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "shelfAddedAt")
        let legacyData = try JSONSerialization.data(withJSONObject: json)
        let legacyRecord = try JSONDecoder().decode(SavedFoodRecord.self, from: legacyData)
        #expect(legacyRecord.shelfAddedAt == nil)
        let legacy = legacyRecord.makeModel()
        #expect(legacy.isOnShelf)
        #expect(legacy.shelfAddedAt == nil)
        #expect(!legacy.isAvailableOnShelf(at: now))
        legacyRecord.apply(to: existing)
        #expect(existing.shelfAddedAt == nil)
        #expect(!existing.isAvailableOnShelf(at: now))

        // Old exports might not have either recency field.
        json.removeValue(forKey: "lastUsedAt")
        let olderRecord = try JSONDecoder().decode(
            SavedFoodRecord.self, from: JSONSerialization.data(withJSONObject: json)
        )
        #expect(olderRecord.lastUsedAt == food.createdAt)
        #expect(!olderRecord.makeModel().isAvailableOnShelf(at: now))
    }

    @Test func expiredShelfDoesNotChangeFourteenDayCosmeticArchiveRule() {
        let reference = Date.now
        let eightDayOld = food(lastUsed: reference.addingTimeInterval(-8 * day))
        eightDayOld.isOnShelf = true
        let fifteenDayOld = food(lastUsed: reference.addingTimeInterval(-15 * day))
        fifteenDayOld.isOnShelf = true

        #expect(!eightDayOld.isAvailableOnShelf(at: reference))
        #expect(!eightDayOld.isArchivedInFoodBank)
        #expect(!fifteenDayOld.isAvailableOnShelf(at: reference))
        #expect(fifteenDayOld.isArchivedInFoodBank)
        #expect(fifteenDayOld.archivedAt == nil)
        #expect(FoodBankSearchQuery("oats").includes(isArchived: fifteenDayOld.isArchivedInFoodBank, in: .foodBank))
        #expect(FoodBankSearchQuery("").includes(isArchived: fifteenDayOld.isArchivedInFoodBank, in: .archive))
    }
}
