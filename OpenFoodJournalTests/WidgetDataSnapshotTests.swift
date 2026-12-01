// AGPL-3.0 License

import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct WidgetDataSnapshotTests {
    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(secondsFromGMT: 0)!
        return result
    }

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 12))!
    }

    @Test func privateStoreURLPreservesPreviouslyUnnamedDefaultLocation() {
        // Debug's old automatic configuration has no group entitlement.
        // Compare URL values without opening a durable model store.
        let old = ModelConfiguration(cloudKitDatabase: .none)
        let explicit = MacrosApp.journalStoreConfiguration(cloudKitDatabase: .none)
        #expect(old.url.standardizedFileURL == explicit.url.standardizedFileURL)
        #expect(explicit.groupAppContainerIdentifier == nil)
        #expect(OFJWidgetDataChannel.groupIdentifier == nil)
    }

    @Test func actualJournalValuesAndPartialCoverageAreCopiedWithoutRawEntries() throws {
        let log = DailyLog(date: now, calendar: calendar)
        let food = NutritionEntry(name: "PRIVATE-FIXTURE-NAME", mealType: .breakfast,
                                  calories: 450, protein: 18, carbs: 32, fat: 12,
                                  micronutrients: ["fiber": .init(value: 4000, unit: "mg"),
                                                   "sodium": .init(value: 0.3, unit: "g")])
        let other = NutritionEntry(name: "PRIVATE-FIXTURE-NAME-2", mealType: .lunch,
                                   calories: 600, protein: 21, carbs: 58, fat: 14,
                                   micronutrients: ["iron": .init(value: 0, unit: "mg")])
        log.entries = [food, other]
        let duplicate = DailyLog(date: now, calendar: calendar)
        duplicate.entries = [NutritionEntry(name: "PRIVATE-FIXTURE-DUPLICATE", calories: 12, protein: 1, carbs: 1, fat: 1)]
        let snapshot = WidgetSnapshotBuilder.make(logs: [duplicate, log], now: now, calendar: calendar)
        #expect(snapshot.isValid(calendar: calendar))
        let today = try #require(snapshot.today)
        #expect(today.entryCount == 2)
        #expect(today.count(.breakfast) == 1)
        #expect(today.count(.lunch) == 1)
        #expect(today.count(.snack) == 0)
        #expect(today.reading(.protein) == .init(amount: 39, coveredEntries: 2))
        #expect(today.reading(.fiber) == .init(amount: 4, coveredEntries: 1))
        #expect(abs((today.reading(.sodium)?.amount ?? -1) - 300) < 0.001)
        #expect(today.reading(.sodium)?.coveredEntries == 1)
        #expect(today.reading(.iron) == .init(amount: 0, coveredEntries: 1))
        #expect(today.reading(.calcium) == nil)
        #expect(snapshot.days.dropLast().allSatisfy { $0.entryCount == 0 && $0.readings.isEmpty })
        let bytes = try JSONEncoder().encode(snapshot)
        let json = try #require(String(data: bytes, encoding: .utf8))
        #expect(!json.contains("PRIVATE-FIXTURE"))
        #expect(!json.contains(food.id.uuidString))
        #expect(!json.contains("goal"))
        #expect(!json.contains("HealthKit"))
        #expect(try JSONDecoder().decode(OFJWidgetDataSnapshot.self, from: bytes) == snapshot)
    }

    @Test func staleAfterMidnightExpiryOrTimeZoneChangeAndMalformedDataFailsClosed() throws {
        let snapshot = WidgetSnapshotBuilder.make(logs: [], now: now, calendar: calendar)
        #expect(OFJWidgetDataState.evaluate(snapshot, now: now, calendar: calendar) == .fresh(snapshot))
        #expect(OFJWidgetDataState.evaluate(snapshot, now: snapshot.expiry(calendar: calendar), calendar: calendar) == .stale)
        var moved = calendar
        moved.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        #expect(OFJWidgetDataState.evaluate(snapshot, now: now, calendar: moved) == .stale)
        #expect(OFJWidgetDataState.evaluate(snapshot, now: now.addingTimeInterval(-1), calendar: calendar) == .unavailable)
        let malformed = OFJWidgetDataSnapshot(publishedAt: now, calendar: calendar, days: [])
        #expect(OFJWidgetDataState.evaluate(malformed, now: now, calendar: calendar) == .unavailable)
        let late = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 23))!
        let lateSnapshot = WidgetSnapshotBuilder.make(logs: [], now: late, calendar: calendar)
        #expect(lateSnapshot.expiry(calendar: calendar) == calendar.dateInterval(of: .day, for: late)?.end)
    }

    @Test func publisherIsOptInAndRevocationRemovesSnapshot() throws {
        let testRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: testRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: testRoot) }
        let defaultsName = "widget-data-test-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        let container = try ModelContainer(for: DailyLog.self, NutritionEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, groupContainer: .none, cloudKitDatabase: .none))
        let context = container.mainContext
        let log = DailyLog(date: now, calendar: calendar)
        context.insert(log)
        let food = NutritionEntry(name: "Fixture", calories: 400, protein: 18, carbs: 35, fat: 12)
        context.insert(food)
        log.entries = [food]
        try context.save()
        var reloads = 0
        let publisher = WidgetSnapshotPublisher(modelContext: context, supported: true, defaults: defaults,
                                                directory: { testRoot }, reload: { reloads += 1 })
        let file = testRoot.appendingPathComponent(OFJWidgetDataChannel.fileName)
        #expect(!publisher.enabled)
        publisher.publish(now: now, calendar: calendar)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        publisher.setEnabled(true)
        publisher.publish(now: now, calendar: calendar)
        #expect(FileManager.default.fileExists(atPath: file.path))
        let read = OFJWidgetDataState.read(directory: testRoot, now: now, calendar: calendar)
        if case .fresh(let snapshot) = read {
            #expect(snapshot.today?.reading(.protein)?.amount == 18)
        } else {
            Issue.record("A valid publication should read as fresh")
        }
        #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        publisher.setEnabled(false)
        #expect(!defaults.bool(forKey: WidgetSnapshotPublisher.enabledKey))
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(OFJWidgetDataState.read(directory: testRoot, now: now, calendar: calendar) == .notEnabled)
        #expect(reloads > 0)
    }

    @Test func catalogUsesNeutralConfigurableDataAndNoDefaultEnergy() {
        #expect(OFJWidgetDataLayout.allCases.count == 5)
        #expect(!OFJWidgetDataSelection().includeEnergy)
        #expect(OFJWidgetDataSelection().layout == .activity)
        #expect(!OFJWidgetDataSelection().overviewMetrics.contains(.energy))
        #expect(OFJWidgetDataSelection(layout: .overview, includeEnergy: true).overviewMetrics.contains(.energy))
        let custom = OFJWidgetDataSelection(layout: .overview, includeEnergy: false,
                                            includeProtein: false, includeCarbohydrates: true,
                                            includeFat: false, includeFiber: true)
        #expect(custom.overviewMetrics == [.carbohydrates, .fiber])
        let none = OFJWidgetDataSelection(layout: .overview, includeEnergy: false,
                                          includeProtein: false, includeCarbohydrates: false,
                                          includeFat: false, includeFiber: false)
        #expect(none.overviewMetrics.isEmpty)
        let cases = OFJWidgetDataArtworkCase.allCases
        #expect(cases.filter { $0.footprint == .large }.count == 3)
        #expect(cases.filter { $0.footprint == .medium }.count == 5)
        #expect(cases.filter { $0.footprint == .small }.count == 2)
    }
}
