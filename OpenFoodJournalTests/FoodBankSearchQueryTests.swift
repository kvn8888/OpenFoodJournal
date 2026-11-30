import Testing
@testable import OpenFoodJournal

struct FoodBankSearchQueryTests {
    @Test(arguments: [
        "Harbor", "Yogurt", "harbor yogurt", "YOGURT HARBOR",
        "Harbor Valley yogurt", "valley strawberry harbor", "har yog",
        "berry val", "  harbor\t yogurt\n ", "harbor–yogurt",
        "harbor / yogurt", "harbor harbor yogurt"
    ])
    func termsCanSpanFieldsInEitherOrder(text: String) {
        let query = FoodBankSearchQuery(text)
        #expect(query.matches(name: "Strawberry Yogurt", brand: "Harbor Valley"))
    }

    @Test(arguments: [
        "harbor milk", "Summit yogurt", "harbor valley blueberry",
        "harbor yogurt unavailable", "harborstrawberry", "valleystrawberry"
    ])
    func requiresEveryTermWithoutMergingUnrelatedWords(text: String) {
        #expect(!FoodBankSearchQuery(text).matches(name: "Strawberry Yogurt", brand: "Harbor Valley"))
    }

    @Test func foldsCaseAccentsWidthAndApostrophes() {
        #expect(FoodBankSearchQuery("cafe creme brulee").matches(name: "Crème brûlée", brand: "CAFÉ"))
        #expect(FoodBankSearchQuery("bakers oat").matches(name: "Oat Bar", brand: "Baker’s"))
        #expect(FoodBankSearchQuery("baker's oat").matches(name: "Oat Bar", brand: "BAKERS"))
        #expect(FoodBankSearchQuery("café CREME").matches(name: "Creme", brand: "Cafe"))
        #expect(FoodBankSearchQuery("ｏａｔ bar").matches(name: "Oat Bar", brand: nil))
    }

    @Test func missingOrBlankBrandDoesNotPreventNameSearch() {
        for brand in [nil, "", " \t\n"] as [String?] {
            #expect(FoodBankSearchQuery("brown rice").matches(name: "Brown Rice", brand: brand))
            #expect(!FoodBankSearchQuery("rice harbor").matches(name: "Brown Rice", brand: brand))
        }
    }

    @Test(arguments: ["", " ", "\n\t  ", "— / ...", "’"])
    func emptyQueriesBrowseOnlyTheAppropriateArchiveScope(text: String) {
        let query = FoodBankSearchQuery(text)
        #expect(query.isEmpty)
        #expect(query.matches(name: "Rice", brand: nil))
        #expect(query.includes(isArchived: false, in: .foodBank))
        #expect(!query.includes(isArchived: true, in: .foodBank))
        #expect(!query.includes(isArchived: false, in: .archive))
        #expect(query.includes(isArchived: true, in: .archive))
    }

    @Test func nonemptyQuerySearchesWholeFoodBankButArchiveRemainsArchivedOnly() {
        let query = FoodBankSearchQuery("harbor rice")
        #expect(!query.isEmpty)
        #expect(query.includes(isArchived: false, in: .foodBank))
        #expect(query.includes(isArchived: true, in: .foodBank))
        #expect(!query.includes(isArchived: false, in: .archive))
        #expect(query.includes(isArchived: true, in: .archive))
        #expect(query.matches(name: "Brown Rice", brand: "Harbor"))
        #expect(!query.matches(name: "Brown Rice", brand: "Other"))
    }
}
