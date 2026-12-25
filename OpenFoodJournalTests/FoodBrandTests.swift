import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct FoodBrandTests {
    @Test func spellingsOfOneBrandMatch() {
        for spelling in ["LACTAID", "lactaid", " Lactaid ", "Lact\u{00E1}id"] {
            #expect(FoodBrand.key(spelling) == FoodBrand.key("Lactaid"))
        }
        #expect(FoodBrand.key("Hershey\u{2019}s") == FoodBrand.key("Hersheys"))
        #expect(FoodBrand.key("Dr. Pepper") == FoodBrand.key("Dr Pepper"))
        #expect(FoodBrand.key("  ") == nil)
        #expect(FoodBrand.key("&!") != nil)
    }

    @Test func similarNamesStaySeparate() {
        #expect(FoodBrand.key("Kirkland") != FoodBrand.key("Kirkland Signature"))
        #expect(FoodBrand.key("Blue") != FoodBrand.key("Blue Diamond"))
    }

    @Test func shownSpellingIsTheMostUsedThenMixedCase() {
        #expect(FoodBrand.preferredSpelling(["LACTAID": 3, "Lactaid": 1]) == "LACTAID")
        #expect(FoodBrand.preferredSpelling(["LACTAID": 2, "Lactaid": 2]) == "Lactaid")
        #expect(FoodBrand.matchingSpelling(for: "lactaid", in: ["Lactaid", nil, "Fage"]) == "Lactaid")
        #expect(FoodBrand.matchingSpelling(for: " Chobani ", in: ["Lactaid"]) == "Chobani")
    }

    @Test func assistantReusesTheSavedSpellingAndCanListBrands() async throws {
        let harness = try ChatTestHarness()
        for (name, brand) in [("Milk", "Lactaid"), ("Ice cream", "Lactaid"), ("Cottage cheese", "LACTAID"), ("Nuts", "Kirkland")] {
            harness.context.insert(SavedFood(name: name, brand: brand, calories: 100, protein: 5, carbs: 10, fat: 3))
        }
        try harness.context.save()
        _ = try #require(await harness.runTool("save_food", args: .object([
            "name": .string("Kefir"), "brand": .string("LACTAID"), "calories": .number(110),
            "protein": .number(8), "carbs": .number(12), "fat": .number(2),
        ])))
        let foods = try harness.context.fetch(FetchDescriptor<SavedFood>())
        #expect(foods.first { $0.name == "Kefir" }?.brand == "Lactaid")
        #expect(foods.first { $0.name == "Cottage cheese" }?.brand == "LACTAID", "Saving must not rewrite other foods")
        let record = try #require(await harness.runTool("list_brands"))
        #expect(record.status == .completed)
        let options = FoodBankBrandCatalog.options(in: foods, includeUnbranded: false)
        #expect(options.map(\.name) == ["Kirkland", "Lactaid"])
        #expect(options.last?.count == 4)
    }
}
