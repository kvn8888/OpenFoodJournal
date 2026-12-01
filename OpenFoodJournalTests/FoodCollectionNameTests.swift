import Foundation
import Testing
@testable import OpenFoodJournal

@MainActor
struct FoodCollectionNameTests {
    @Test func defaultsAndReversibleLocalPreference() throws {
        let suite = "FoodCollectionNameTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(FoodCollectionName.stored(in: defaults) == .savedFoods)
        defaults.set(true, forKey: FoodCollectionName.usePantryKey)
        #expect(FoodCollectionName.stored(in: defaults) == .pantry)
        defaults.set(false, forKey: FoodCollectionName.usePantryKey)
        #expect(FoodCollectionName.stored(in: defaults) == .savedFoods)
    }

    @Test func selectedNameChangesPresentationNotNavigationIdentity() {
        #expect(FoodCollectionName.savedFoods.title == "Saved Foods")
        #expect(FoodCollectionName.pantry.title == "Pantry")
        #expect(FoodCollectionName.pantry.fromTitle == "From Pantry")
        #expect(FoodCollectionName.pantry.searchPrompt == "Search pantry")
        #expect(FoodCollectionName.pantry.emptyTitle == "Pantry is empty")
        #expect(AppTab.foodBank.rawValue == "foodBank")
    }

    @Test func aliasesSearchBothNamesAndSelectedBreadcrumb() throws {
        for collection in [FoodCollectionName.savedFoods, .pantry] {
            for term in ["pantry", "saved foods", "food bank"] {
                let results = SettingsHubSearchIndex.results(for: term, in: .preview, collection: collection)
                let destination = try #require(results.first { $0.route == .foodBank })
                #expect(destination.title == collection.title)
                #expect(results.contains { $0.route == .appearance })
            }
            let shelf = try #require(SettingsHubSearchIndex.results(for: "shelf", in: .preview, collection: collection).first { $0.route == .shelf })
            #expect(shelf.crumb == collection.title)
        }
    }

    @Test func iCloudStatusIsDiscoverable() {
        #expect(SettingsHubSearchIndex.results(for: "icloud sync", in: .preview).contains { $0.route == .data && $0.title == "iCloud sync" })
    }
}
