import Foundation
import Testing
@testable import OpenFoodJournal

@MainActor
struct MicronutrientGoalTests {
    @Test func overridesPersistResetAndPreserveFDAReferences() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let goals = UserGoals(defaults: defaults)
        let sodium = KnownMicronutrients.sodium
        #expect(goals.target(for: sodium) == sodium.dailyValue)
        goals.setTarget(1_850.5, for: sodium)
        goals.setTarget(.nan, for: sodium)
        #expect(UserGoals(defaults: defaults).target(for: sodium) == 1_850.5)
        #expect(goals.target(for: KnownMicronutrients.fiber) == KnownMicronutrients.fiber.dailyValue)
        let record = try JSONDecoder().decode(UserGoalsRecord.self, from: JSONEncoder().encode(UserGoalsRecord(goals: goals)))
        #expect(record.micronutrientOverrides?[sodium.id] == 1_850.5)
        let legacy = Data(#"{"dailyCalories":2000,"dailyProtein":150,"dailyCarbs":200,"dailyFat":65}"#.utf8)
        #expect(try JSONDecoder().decode(UserGoalsRecord.self, from: legacy).micronutrientOverrides == nil)
        goals.setTarget(nil, for: sodium)
        #expect(UserGoals(defaults: defaults).target(for: sodium) == sodium.dailyValue)
    }
}
